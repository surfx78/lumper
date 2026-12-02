#include "net/net.h"
#include "net/net_protocol.h"
#include "core/config.h"

#include <stdio.h>
#include <string.h>

static bool can_host_emit_fx(const NetSession *s) {
    return (s != NULL &&
            s->role == NET_ROLE_HOST &&
            s->peer_connected &&
            s->handshake_complete &&
            s->transport != NULL);
}

static void fx_queue_push(NetSession *s, const NetFxEvent *ev) {
    if (!s || !ev) return;
    if (s->fx_count >= (uint32_t)NET_FX_QUEUE_CAP) {
        s->fx_head = (s->fx_head + 1u) % (uint32_t)NET_FX_QUEUE_CAP;
        s->fx_count--;
    }
    s->fx_queue[s->fx_tail] = *ev;
    s->fx_tail = (s->fx_tail + 1u) % (uint32_t)NET_FX_QUEUE_CAP;
    s->fx_count++;
}

static void send_hello(NetSession *s) {
    uint8_t buf[8];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_HELLO);
    net_wr_u16(buf, &off, (uint16_t)LUMPER_NET_PROTOCOL_VER);
    net_wr_u8(buf, &off, s->local_ready ? 1u : 0u);
    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
        net_transport_flush(s->transport);
    }
}

static void send_welcome(NetSession *s) {
    uint8_t buf[16];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_WELCOME);
    net_wr_u16(buf, &off, (uint16_t)LUMPER_NET_PROTOCOL_VER);
    net_wr_u8(buf, &off, 1u);
    net_wr_u8(buf, &off, (uint8_t)s->lobby_level);
    net_wr_u8(buf, &off, s->local_ready ? 1u : 0u);
    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
        net_transport_flush(s->transport);
    }
}

static void send_lobby_state(NetSession *s) {
    if (!s->peer_connected || !s->transport) return;
    uint8_t buf[8];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_LOBBY_STATE);
    net_wr_u8(buf, &off, s->local_ready ? 1u : 0u);
    net_wr_u8(buf, &off, (uint8_t)s->lobby_level);
    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
        net_transport_flush(s->transport);
    }
}

bool net_session_global_init(void) {
    return net_transport_global_init();
}

void net_session_global_shutdown(void) {
    net_transport_global_shutdown();
}

void net_session_init(NetSession *s) {
    memset(s, 0, sizeof(*s));
    s->role = NET_ROLE_NONE;
    s->state = NET_STATE_IDLE;
    s->lobby_level = 1;
    s->port = LUMPER_NET_DEFAULT_PORT;
    snprintf(s->target_ip, sizeof(s->target_ip), "127.0.0.1");
    snprintf(s->status_text, sizeof(s->status_text), "Select Host or Client to start ENet session.");
}

void net_session_reset_gameplay_sync(NetSession *s) {
    if (!s) return;
    s->local_input_seq = 0;
    s->remote_input_seq = 0;
    s->remote_input_mask = 0;
    s->has_remote_input = false;
    s->last_snap_tick = 0;
    s->has_new_snap = false;
    memset(&s->latest_snap, 0, sizeof(s->latest_snap));
    s->fx_head = 0;
    s->fx_tail = 0;
    s->fx_count = 0;
    memset(s->fx_queue, 0, sizeof(s->fx_queue));
}

void net_session_disconnect(NetSession *s) {
    if (!s) return;
    if (s->transport) {
        net_transport_destroy(s->transport);
        s->transport = NULL;
    }
    s->role = NET_ROLE_NONE;
    s->state = NET_STATE_IDLE;
    s->peer_connected = false;
    s->handshake_complete = false;
    s->local_ready = false;
    s->remote_ready = false;
    s->rtt_ms = 0;
    s->start_game_received = false;
    net_session_reset_gameplay_sync(s);
    snprintf(s->status_text, sizeof(s->status_text), "Disconnected. Ready to host or join.");
}

bool net_session_start_host(NetSession *s, uint16_t port) {
    net_session_disconnect(s);

    s->transport = net_transport_create_host(port);
    if (!s->transport) {
        s->state = NET_STATE_ERROR;
        snprintf(s->status_text, sizeof(s->status_text),
                 "Failed to bind UDP port %u (port in use?)", (unsigned int)port);
        return false;
    }

    s->role = NET_ROLE_HOST;
    s->state = NET_STATE_HOSTING_WAIT;
    s->local_slot = 0;
    s->local_ready = true;
    s->remote_ready = false;
    s->port = port;
    snprintf(s->status_text, sizeof(s->status_text),
             "Hosting on UDP :%u - waiting for P2 to join...", (unsigned int)port);
    return true;
}

bool net_session_start_client(NetSession *s, const char *ip, uint16_t port) {
    net_session_disconnect(s);

    s->transport = net_transport_create_client(ip, port);
    if (!s->transport) {
        s->state = NET_STATE_ERROR;
        snprintf(s->status_text, sizeof(s->status_text),
                 "Invalid host address %s:%u", ip ? ip : "?", (unsigned int)port);
        return false;
    }

    s->role = NET_ROLE_CLIENT;
    s->state = NET_STATE_CONNECTING;
    s->local_slot = 1;
    s->local_ready = true;
    s->remote_ready = false;
    s->port = port;
    snprintf(s->target_ip, sizeof(s->target_ip), "%s", ip);
    snprintf(s->status_text, sizeof(s->status_text),
             "Connecting to %s:%u ...", s->target_ip, (unsigned int)port);
    return true;
}

static void parse_world_snap(NetSession *s, const uint8_t *data, size_t len) {
    /* Minimum header (12) + 2 players (52) + boss (20) + 3 counts (3) = 87 bytes */
    if (len < 87) return;

    size_t off = 1; /* skip pkt_type */
    NetWorldSnap tmp;
    memset(&tmp, 0, sizeof(tmp));

    tmp.tick           = net_rd_u32(data, &off);
    tmp.stage_time_sec = net_rd_f32(data, &off);
    tmp.level_id       = net_rd_u8(data, &off);
    tmp.screen_state   = net_rd_u8(data, &off);
    tmp.world_flags    = net_rd_u8(data, &off);

    /* Drop stale out-of-order UDP snapshots unless a stage reset occurred */
    if (s->last_snap_tick > 0 && tmp.tick < s->last_snap_tick && (s->last_snap_tick - tmp.tick) < 30u) {
        return;
    }

    for (int i = 0; i < 2; ++i) {
        NetPlayerSnap *p = &tmp.players[i];
        p->x             = net_rd_f32(data, &off);
        p->y             = net_rd_f32(data, &off);
        p->vx            = net_rd_f32(data, &off);
        p->vy            = net_rd_f32(data, &off);
        p->hp            = net_rd_u8(data, &off);
        p->max_hp        = net_rd_u8(data, &off);
        p->anim          = net_rd_u8(data, &off);
        p->charge_tier   = net_rd_u8(data, &off);
        p->charge_pct_u8 = net_rd_u8(data, &off);
        p->flags         = net_rd_u8(data, &off);
        p->death_timer   = net_rd_f32(data, &off);
    }

    tmp.boss.type         = net_rd_u8(data, &off);
    tmp.boss.state        = net_rd_u8(data, &off);
    tmp.boss.hp           = net_rd_u16(data, &off);
    tmp.boss.max_hp       = net_rd_u16(data, &off);
    tmp.boss.x            = net_rd_f32(data, &off);
    tmp.boss.y            = net_rd_f32(data, &off);
    tmp.boss.flags        = net_rd_u8(data, &off);
    tmp.boss.pattern_step = net_rd_u8(data, &off);
    tmp.boss.state_timer  = net_rd_f32(data, &off);

    if (off + 1 > len) return;
    uint8_t ec = net_rd_u8(data, &off);
    if (ec > NET_MAX_SNAP_ENEMIES || off + (size_t)ec * 13u > len) return;
    tmp.enemy_count = ec;
    for (uint8_t i = 0; i < ec; ++i) {
        NetEnemySnap *e = &tmp.enemies[i];
        e->index  = net_rd_u8(data, &off);
        e->kind   = net_rd_u8(data, &off);
        e->hp     = net_rd_u8(data, &off);
        e->max_hp = net_rd_u8(data, &off);
        e->flags  = net_rd_u8(data, &off);
        e->x      = net_rd_f32(data, &off);
        e->y      = net_rd_f32(data, &off);
    }

    if (off + 1 > len) return;
    uint8_t pc = net_rd_u8(data, &off);
    if (pc > NET_MAX_SNAP_PICKUPS || off + (size_t)pc * 9u > len) return;
    tmp.pickup_count = pc;
    for (uint8_t i = 0; i < pc; ++i) {
        NetPickupSnap *pk = &tmp.pickups[i];
        pk->x       = net_rd_f32(data, &off);
        pk->y       = net_rd_f32(data, &off);
        pk->life_u8 = net_rd_u8(data, &off);
    }

    if (off + 1 > len) return;
    uint8_t prc = net_rd_u8(data, &off);
    if (prc > NET_MAX_SNAP_PROJS || off + (size_t)prc * 18u > len) return;
    tmp.proj_count = prc;
    for (uint8_t i = 0; i < prc; ++i) {
        NetProjSnap *pr = &tmp.projs[i];
        pr->kind       = net_rd_u8(data, &off);
        pr->owner_slot = (int8_t)net_rd_u8(data, &off);
        pr->x          = net_rd_f32(data, &off);
        pr->y          = net_rd_f32(data, &off);
        pr->vx         = net_rd_f32(data, &off);
        pr->vy         = net_rd_f32(data, &off);
    }

    s->latest_snap = tmp;
    s->last_snap_tick = tmp.tick;
    s->has_new_snap = true;
}

static void parse_fx_event(NetSession *s, const uint8_t *data, size_t len) {
    if (len < 2) return;

    size_t off = 1; /* skip pkt_type */
    uint8_t fx_type = net_rd_u8(data, &off);

    NetFxEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.type = (NetFxType)fx_type;

    switch (ev.type) {
        case NET_FX_VFX:
            if (len < 12) return;
            ev.subtype = net_rd_u8(data, &off);
            ev.flags   = net_rd_u8(data, &off);
            ev.x       = net_rd_f32(data, &off);
            ev.y       = net_rd_f32(data, &off);
            fx_queue_push(s, &ev);
            break;

        case NET_FX_POPTEXT: {
            if (len < 12) return;
            ev.flags = net_rd_u8(data, &off);
            ev.x     = net_rd_f32(data, &off);
            ev.y     = net_rd_f32(data, &off);
            uint8_t tlen = net_rd_u8(data, &off);
            if (tlen >= (uint8_t)NET_FX_TEXT_MAX || off + (size_t)tlen > len) {
                return;
            }
            if (tlen > 0) {
                memcpy(ev.text, data + off, tlen);
            }
            ev.text[tlen] = '\0';
            fx_queue_push(s, &ev);
            break;
        }

        case NET_FX_HITFRAME:
            if (len < 19) return;
            ev.flags = net_rd_u8(data, &off);
            ev.x     = net_rd_f32(data, &off);
            ev.y     = net_rd_f32(data, &off);
            ev.a     = net_rd_f32(data, &off);
            ev.b     = net_rd_f32(data, &off);
            fx_queue_push(s, &ev);
            break;

        case NET_FX_SFX:
            if (len < 11) return;
            ev.subtype = net_rd_u8(data, &off);
            ev.a       = net_rd_f32(data, &off);
            ev.b       = net_rd_f32(data, &off);
            fx_queue_push(s, &ev);
            break;

        case NET_FX_TILE_BREAK:
            if (len < 4) return;
            ev.subtype = net_rd_u8(data, &off);
            ev.flags   = net_rd_u8(data, &off);
            fx_queue_push(s, &ev);
            break;

        case NET_FX_NONE:
        default:
            break;
    }
}

static void handle_packet(NetSession *s, const NetTransportEvent *ev) {
    if (ev->data_len < 1) return;
    s->packets_recv++;

    size_t off = 0;
    uint8_t pkt_type = net_rd_u8(ev->data, &off);

    switch ((NetPacketType)pkt_type) {
        case NET_PKT_HELLO:
            if (s->role == NET_ROLE_HOST && ev->data_len >= 4) {
                uint16_t ver = net_rd_u16(ev->data, &off);
                uint8_t c_ready = net_rd_u8(ev->data, &off);
                if (ver != LUMPER_NET_PROTOCOL_VER) {
                    snprintf(s->status_text, sizeof(s->status_text),
                             "Version mismatch from Client (v%u)", (unsigned int)ver);
                    return;
                }
                s->handshake_complete = true;
                s->remote_ready = (c_ready != 0);
                s->state = NET_STATE_CONNECTED;
                send_welcome(s);
                snprintf(s->status_text, sizeof(s->status_text),
                         "P2 Connected! Press DEPLOY CO-OP MISSION to launch.");
            }
            break;

        case NET_PKT_WELCOME:
            if (s->role == NET_ROLE_CLIENT && ev->data_len >= 6) {
                uint16_t ver = net_rd_u16(ev->data, &off);
                uint8_t slot = net_rd_u8(ev->data, &off);
                uint8_t stage = net_rd_u8(ev->data, &off);
                uint8_t h_ready = net_rd_u8(ev->data, &off);
                if (ver != LUMPER_NET_PROTOCOL_VER) {
                    snprintf(s->status_text, sizeof(s->status_text),
                             "Host version mismatch (v%u)", (unsigned int)ver);
                    return;
                }
                s->local_slot = (int)slot;
                if (stage >= 1 && stage <= LUMPER_TOTAL_LEVELS) {
                    s->lobby_level = (int)stage;
                }
                s->remote_ready = (h_ready != 0);
                s->handshake_complete = true;
                s->state = NET_STATE_CONNECTED;
                send_lobby_state(s);
                snprintf(s->status_text, sizeof(s->status_text),
                         "Connected to Host! Waiting for Host to deploy...");
            }
            break;

        case NET_PKT_LOBBY_STATE:
            if (ev->data_len >= 3) {
                uint8_t r_ready = net_rd_u8(ev->data, &off);
                uint8_t stage = net_rd_u8(ev->data, &off);
                s->remote_ready = (r_ready != 0);
                if (s->role == NET_ROLE_CLIENT && stage >= 1 && stage <= LUMPER_TOTAL_LEVELS) {
                    s->lobby_level = (int)stage;
                }
                if (s->role == NET_ROLE_HOST) {
                    snprintf(s->status_text, sizeof(s->status_text),
                             s->remote_ready
                                 ? "P2 Ready! Press DEPLOY CO-OP MISSION."
                                 : "P2 connected (not ready yet).");
                }
            }
            break;

        case NET_PKT_START_GAME:
            if (s->role == NET_ROLE_CLIENT && ev->data_len >= 6) {
                uint8_t level_id = net_rd_u8(ev->data, &off);
                uint32_t seed = net_rd_u32(ev->data, &off);
                if (level_id != LUMPER_NET_LEVEL_CREDITS &&
                    (level_id < 1 || level_id > LUMPER_TOTAL_LEVELS)) {
                    level_id = 1;
                }
                s->start_level_id = (int)level_id;
                if (level_id != LUMPER_NET_LEVEL_CREDITS) {
                    s->lobby_level = (int)level_id;
                }
                s->session_seed = seed;
                s->start_game_received = true;
                net_session_reset_gameplay_sync(s);
                snprintf(s->status_text, sizeof(s->status_text),
                         (level_id == LUMPER_NET_LEVEL_CREDITS)
                             ? "Host entered Credits!"
                             : "Host launched Stage 0%d!",
                         s->start_level_id);
            }
            break;

        case NET_PKT_CLIENT_INPUT:
            if (s->role == NET_ROLE_HOST && ev->data_len >= 7) {
                uint32_t seq = net_rd_u32(ev->data, &off);
                uint16_t mask = net_rd_u16(ev->data, &off);
                if (!s->has_remote_input || seq >= s->remote_input_seq || (s->remote_input_seq - seq) > 60u) {
                    s->remote_input_seq = seq;
                    s->remote_input_mask = mask;
                    s->has_remote_input = true;
                }
            }
            break;

        case NET_PKT_WORLD_SNAP:
            if (s->role == NET_ROLE_CLIENT) {
                parse_world_snap(s, ev->data, ev->data_len);
            }
            break;

        case NET_PKT_FX_EVENT:
            if (s->role == NET_ROLE_CLIENT) {
                parse_fx_event(s, ev->data, ev->data_len);
            }
            break;

        default:
            break;
    }
}

void net_session_update(NetSession *s) {
    if (!s || !s->transport) return;

    NetTransportEvent ev;
    int guard = 0;
    while (guard < 96 && net_transport_poll(s->transport, &ev)) {
        guard++;
        switch (ev.type) {
            case NET_EV_CONNECT:
                s->peer_connected = true;
                if (s->role == NET_ROLE_CLIENT) {
                    send_hello(s);
                    snprintf(s->status_text, sizeof(s->status_text),
                             "Link established - completing handshake...");
                } else {
                    snprintf(s->status_text, sizeof(s->status_text),
                             "Peer incoming - verifying handshake...");
                }
                break;

            case NET_EV_DISCONNECT:
                s->peer_connected = false;
                s->handshake_complete = false;
                s->remote_ready = false;
                s->rtt_ms = 0;
                s->remote_input_mask = 0;
                s->has_remote_input = false;
                if (s->role == NET_ROLE_HOST) {
                    s->state = NET_STATE_HOSTING_WAIT;
                    snprintf(s->status_text, sizeof(s->status_text),
                             "P2 disconnected. Waiting on UDP :%u ...", (unsigned int)s->port);
                } else {
                    net_transport_destroy(s->transport);
                    s->transport = NULL;
                    s->role = NET_ROLE_NONE;
                    s->state = NET_STATE_ERROR;
                    snprintf(s->status_text, sizeof(s->status_text),
                             "Disconnected from Host (timeout or closed).");
                    return;
                }
                break;

            case NET_EV_PACKET:
                handle_packet(s, &ev);
                break;

            case NET_EV_NONE:
            default:
                break;
        }
    }

    if (s->peer_connected && s->transport) {
        s->rtt_ms = net_transport_get_rtt_ms(s->transport);
    }
}

void net_session_flush(NetSession *s) {
    if (s && s->transport) {
        net_transport_flush(s->transport);
    }
}

void net_session_set_ready(NetSession *s, bool ready) {
    if (!s) return;
    s->local_ready = ready;
    if (s->handshake_complete) {
        send_lobby_state(s);
    }
}

void net_session_set_level(NetSession *s, int level_id) {
    if (!s) return;
    if (level_id < 1) level_id = 1;
    if (level_id > LUMPER_TOTAL_LEVELS) level_id = LUMPER_TOTAL_LEVELS;
    s->lobby_level = level_id;
    if (s->role == NET_ROLE_HOST && s->handshake_complete) {
        send_lobby_state(s);
    }
}

static bool send_start_packet(NetSession *s, uint8_t level_code) {
    if (!s || s->role != NET_ROLE_HOST || !s->handshake_complete || !s->peer_connected) {
        return false;
    }

    s->session_seed = 0x4C554D50u ^ ((uint32_t)level_code * 1013u);
    net_session_reset_gameplay_sync(s);

    uint8_t buf[16];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_START_GAME);
    net_wr_u8(buf, &off, level_code);
    net_wr_u32(buf, &off, s->session_seed);

    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
        net_transport_flush(s->transport);
        return true;
    }
    return false;
}

bool net_session_host_launch_game(NetSession *s, int level_id) {
    if (level_id < 1) level_id = 1;
    if (level_id > LUMPER_TOTAL_LEVELS) level_id = LUMPER_TOTAL_LEVELS;
    if (s) s->lobby_level = level_id;
    return send_start_packet(s, (uint8_t)level_id);
}

bool net_session_host_launch_credits(NetSession *s) {
    return send_start_packet(s, (uint8_t)LUMPER_NET_LEVEL_CREDITS);
}

bool net_session_consume_start_game(NetSession *s, int *out_level_id) {
    if (!s || !s->start_game_received) {
        return false;
    }
    s->start_game_received = false;
    if (out_level_id) {
        *out_level_id = s->start_level_id;
    }
    return true;
}

bool net_session_is_active(const NetSession *s) {
    return (s != NULL && s->transport != NULL && s->state != NET_STATE_IDLE);
}

void net_session_send_client_input(NetSession *s, uint16_t input_mask) {
    if (!s || s->role != NET_ROLE_CLIENT || !s->peer_connected || !s->transport) {
        return;
    }
    s->local_input_seq++;

    uint8_t buf[12];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_CLIENT_INPUT);
    net_wr_u32(buf, &off, s->local_input_seq);
    net_wr_u16(buf, &off, input_mask);

    if (net_transport_send(s->transport, NET_CH_UNRELIABLE, buf, off, false)) {
        s->packets_sent++;
    }
}

uint16_t net_session_get_remote_input_mask(const NetSession *s) {
    if (!s || !s->peer_connected || !s->has_remote_input) {
        return 0u;
    }
    return s->remote_input_mask;
}

void net_session_send_world_snap(NetSession *s, const NetWorldSnap *snap) {
    if (!s || !snap || s->role != NET_ROLE_HOST || !s->peer_connected || !s->transport) {
        return;
    }

    uint8_t buf[LUMPER_NET_MAX_PACKET];
    size_t off = 0;

    net_wr_u8(buf, &off, (uint8_t)NET_PKT_WORLD_SNAP);
    net_wr_u32(buf, &off, snap->tick);
    net_wr_f32(buf, &off, snap->stage_time_sec);
    net_wr_u8(buf, &off, snap->level_id);
    net_wr_u8(buf, &off, snap->screen_state);
    net_wr_u8(buf, &off, snap->world_flags);

    for (int i = 0; i < 2; ++i) {
        const NetPlayerSnap *p = &snap->players[i];
        net_wr_f32(buf, &off, p->x);
        net_wr_f32(buf, &off, p->y);
        net_wr_f32(buf, &off, p->vx);
        net_wr_f32(buf, &off, p->vy);
        net_wr_u8(buf, &off, p->hp);
        net_wr_u8(buf, &off, p->max_hp);
        net_wr_u8(buf, &off, p->anim);
        net_wr_u8(buf, &off, p->charge_tier);
        net_wr_u8(buf, &off, p->charge_pct_u8);
        net_wr_u8(buf, &off, p->flags);
        net_wr_f32(buf, &off, p->death_timer);
    }

    net_wr_u8(buf, &off, snap->boss.type);
    net_wr_u8(buf, &off, snap->boss.state);
    net_wr_u16(buf, &off, snap->boss.hp);
    net_wr_u16(buf, &off, snap->boss.max_hp);
    net_wr_f32(buf, &off, snap->boss.x);
    net_wr_f32(buf, &off, snap->boss.y);
    net_wr_u8(buf, &off, snap->boss.flags);
    net_wr_u8(buf, &off, snap->boss.pattern_step);
    net_wr_f32(buf, &off, snap->boss.state_timer);

    uint8_t ec = snap->enemy_count;
    if (ec > NET_MAX_SNAP_ENEMIES) ec = NET_MAX_SNAP_ENEMIES;
    net_wr_u8(buf, &off, ec);
    for (uint8_t i = 0; i < ec; ++i) {
        const NetEnemySnap *e = &snap->enemies[i];
        net_wr_u8(buf, &off, e->index);
        net_wr_u8(buf, &off, e->kind);
        net_wr_u8(buf, &off, e->hp);
        net_wr_u8(buf, &off, e->max_hp);
        net_wr_u8(buf, &off, e->flags);
        net_wr_f32(buf, &off, e->x);
        net_wr_f32(buf, &off, e->y);
    }

    uint8_t pc = snap->pickup_count;
    if (pc > NET_MAX_SNAP_PICKUPS) pc = NET_MAX_SNAP_PICKUPS;
    net_wr_u8(buf, &off, pc);
    for (uint8_t i = 0; i < pc; ++i) {
        const NetPickupSnap *pk = &snap->pickups[i];
        net_wr_f32(buf, &off, pk->x);
        net_wr_f32(buf, &off, pk->y);
        net_wr_u8(buf, &off, pk->life_u8);
    }

    uint8_t prc = snap->proj_count;
    if (prc > NET_MAX_SNAP_PROJS) prc = NET_MAX_SNAP_PROJS;
    net_wr_u8(buf, &off, prc);
    for (uint8_t i = 0; i < prc; ++i) {
        const NetProjSnap *pr = &snap->projs[i];
        net_wr_u8(buf, &off, pr->kind);
        net_wr_u8(buf, &off, (uint8_t)pr->owner_slot);
        net_wr_f32(buf, &off, pr->x);
        net_wr_f32(buf, &off, pr->y);
        net_wr_f32(buf, &off, pr->vx);
        net_wr_f32(buf, &off, pr->vy);
    }

    if (off <= LUMPER_NET_MAX_PACKET &&
        net_transport_send(s->transport, NET_CH_UNRELIABLE, buf, off, false)) {
        s->packets_sent++;
    }
}

bool net_session_consume_world_snap(NetSession *s, NetWorldSnap *out_snap) {
    if (!s || !out_snap || !s->has_new_snap) {
        return false;
    }
    *out_snap = s->latest_snap;
    s->has_new_snap = false;
    return true;
}

void net_session_emit_vfx(NetSession *s, uint8_t vfx_kind, float x, float y, int facing) {
    if (!can_host_emit_fx(s)) return;

    uint8_t buf[16];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_FX_EVENT);
    net_wr_u8(buf, &off, (uint8_t)NET_FX_VFX);
    net_wr_u8(buf, &off, vfx_kind);
    net_wr_u8(buf, &off, (facing < 0) ? 1u : 0u);
    net_wr_f32(buf, &off, x);
    net_wr_f32(buf, &off, y);

    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
    }
}

void net_session_emit_poptext(NetSession *s, const char *text, float x, float y, bool heavy) {
    if (!can_host_emit_fx(s) || !text || !*text) return;

    size_t slen = strlen(text);
    if (slen >= (size_t)NET_FX_TEXT_MAX) {
        slen = (size_t)(NET_FX_TEXT_MAX - 1);
    }

    uint8_t buf[48];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_FX_EVENT);
    net_wr_u8(buf, &off, (uint8_t)NET_FX_POPTEXT);
    net_wr_u8(buf, &off, heavy ? 1u : 0u);
    net_wr_f32(buf, &off, x);
    net_wr_f32(buf, &off, y);
    net_wr_u8(buf, &off, (uint8_t)slen);
    memcpy(buf + off, text, slen);
    off += slen;

    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
    }
}

void net_session_emit_hitframe(NetSession *s,
                               float world_x,
                               float world_y,
                               float strength,
                               bool include_invert,
                               float hitstop_sec) {
    if (!can_host_emit_fx(s)) return;

    uint8_t buf[24];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_FX_EVENT);
    net_wr_u8(buf, &off, (uint8_t)NET_FX_HITFRAME);
    net_wr_u8(buf, &off, include_invert ? 1u : 0u);
    net_wr_f32(buf, &off, world_x);
    net_wr_f32(buf, &off, world_y);
    net_wr_f32(buf, &off, strength);
    net_wr_f32(buf, &off, hitstop_sec);

    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
    }
}

void net_session_emit_sfx(NetSession *s, uint8_t sfx_id, float pitch, float volume) {
    if (!can_host_emit_fx(s)) return;

    uint8_t buf[16];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_FX_EVENT);
    net_wr_u8(buf, &off, (uint8_t)NET_FX_SFX);
    net_wr_u8(buf, &off, sfx_id);
    net_wr_f32(buf, &off, pitch);
    net_wr_f32(buf, &off, volume);

    if (net_transport_send(s->transport, NET_CH_UNRELIABLE, buf, off, false)) {
        s->packets_sent++;
    }
}

void net_session_emit_tile_break(NetSession *s, uint8_t tx, uint8_t ty) {
    if (!can_host_emit_fx(s)) return;

    uint8_t buf[8];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_FX_EVENT);
    net_wr_u8(buf, &off, (uint8_t)NET_FX_TILE_BREAK);
    net_wr_u8(buf, &off, tx);
    net_wr_u8(buf, &off, ty);

    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
    }
}

bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev) {
    if (!s || !out_ev || s->fx_count == 0u) {
        return false;
    }
    *out_ev = s->fx_queue[s->fx_head];
    s->fx_head = (s->fx_head + 1u) % (uint32_t)NET_FX_QUEUE_CAP;
    s->fx_count--;
    return true;
}