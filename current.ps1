# apply_phase_6c1.ps1
# Run from: C:\Users\microsoft\CLionProjects\lumper
$ErrorActionPreference = "Stop"

if (-not (Test-Path "CMakeLists.txt") -or -not (Test-Path "src/net/net_session.c")) {
    throw "Run this script from the Lumper project root (C:\Users\microsoft\CLionProjects\lumper)."
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Write-Utf8File {
    param([string]$RelPath, [string]$Content)
    $full = Join-Path (Get-Location) $RelPath
    $normalized = $Content -replace "`r`n", "`n" -replace "`r", "`n"
    [System.IO.File]::WriteAllText($full, $normalized, $utf8NoBom)
    Write-Host "  [OK] $RelPath" -ForegroundColor Green
}

Write-Host "Applying Lumper Phase 6C-1: Synchronized Combat FX, SFX, Callouts & Hit-Frame Shader..." -ForegroundColor Cyan

# Detect exact renderer shake function signature from src/render/renderer.h
$clientShakeHook = "/* renderer shake not found; shader + rumble still active */"
if (Test-Path "src/render/renderer.h") {
    $rHdr = Get-Content "src/render/renderer.h" -Raw
    if ($rHdr -match 'void\s+(renderer_(?!reset_)\w*shake\w*)\s*\(([^)]*)\)') {
        $shakeFn = $Matches[1]
        $shakeParams = $Matches[2]
        $commaCount = ([regex]::Matches($shakeParams, ',')).Count
        if ($commaCount -eq 2) {
            $clientShakeHook = "$shakeFn(renderer, inv ? (5.0f * strength) : (2.6f * strength), inv ? 0.22f : 0.14f);"
        } elseif ($commaCount -eq 1) {
            if ($shakeParams -match 'trauma') {
                $clientShakeHook = "$shakeFn(renderer, inv ? 0.72f : 0.38f);"
            } else {
                $clientShakeHook = "$shakeFn(renderer, inv ? (5.0f * strength) : (2.6f * strength));"
            }
        }
        Write-Host "  [INFO] Detected Client shake hook: $shakeFn ($($commaCount + 1) args)" -ForegroundColor Yellow
    }
}

# 1. src/net/net_protocol.h (Protocol v3)
Write-Utf8File "src/net/net_protocol.h" @'
#ifndef LUMPER_NET_PROTOCOL_H
#define LUMPER_NET_PROTOCOL_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define LUMPER_NET_PROTOCOL_VER  3u
#define LUMPER_NET_MAX_PACKET    1400u
#define LUMPER_NET_LEVEL_CREDITS 255u

/* ENet Channels */
#define NET_CH_RELIABLE          0u
#define NET_CH_UNRELIABLE        1u
#define NET_CH_COUNT             2u

/* Wire Packet Types */
typedef enum NetPacketType {
    NET_PKT_HELLO        = 1, /* Client -> Host: protocol version */
    NET_PKT_WELCOME      = 2, /* Host -> Client: slot, stage, host ready */
    NET_PKT_LOBBY_STATE  = 3, /* Bidirectional: ready flag + selected stage */
    NET_PKT_START_GAME   = 4, /* Host -> Client: synchronized mission/credits launch */
    NET_PKT_CLIENT_INPUT = 5, /* Client -> Host: 60 Hz P2 input mask */
    NET_PKT_WORLD_SNAP   = 6, /* Host -> Client: authoritative world state */
    NET_PKT_FX_EVENT     = 7  /* Phase 6C-1: synchronized VFX, callouts, SFX & Hit-Frame */
} NetPacketType;

/* Portable Little-Endian Byte Writers */
static inline void net_wr_u8(uint8_t *buf, size_t *off, uint8_t v) {
    buf[(*off)++] = v;
}

static inline void net_wr_u16(uint8_t *buf, size_t *off, uint16_t v) {
    buf[(*off)++] = (uint8_t)(v & 0xFFu);
    buf[(*off)++] = (uint8_t)((v >> 8) & 0xFFu);
}

static inline void net_wr_u32(uint8_t *buf, size_t *off, uint32_t v) {
    buf[(*off)++] = (uint8_t)(v & 0xFFu);
    buf[(*off)++] = (uint8_t)((v >> 8) & 0xFFu);
    buf[(*off)++] = (uint8_t)((v >> 16) & 0xFFu);
    buf[(*off)++] = (uint8_t)((v >> 24) & 0xFFu);
}

static inline void net_wr_f32(uint8_t *buf, size_t *off, float v) {
    uint32_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    net_wr_u32(buf, off, bits);
}

/* Portable Little-Endian Byte Readers */
static inline uint8_t net_rd_u8(const uint8_t *buf, size_t *off) {
    return buf[(*off)++];
}

static inline uint16_t net_rd_u16(const uint8_t *buf, size_t *off) {
    uint16_t b0 = (uint16_t)buf[(*off)++];
    uint16_t b1 = (uint16_t)buf[(*off)++];
    return (uint16_t)(b0 | (uint16_t)(b1 << 8));
}

static inline uint32_t net_rd_u32(const uint8_t *buf, size_t *off) {
    uint32_t b0 = (uint32_t)buf[(*off)++];
    uint32_t b1 = (uint32_t)buf[(*off)++];
    uint32_t b2 = (uint32_t)buf[(*off)++];
    uint32_t b3 = (uint32_t)buf[(*off)++];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

static inline float net_rd_f32(const uint8_t *buf, size_t *off) {
    uint32_t bits = net_rd_u32(buf, off);
    float v = 0.0f;
    memcpy(&v, &bits, sizeof(v));
    return v;
}

#endif /* LUMPER_NET_PROTOCOL_H */
'@

# 2. src/net/net.h (Strict POD-only header, zero Raylib/ENet/Windows includes)
Write-Utf8File "src/net/net.h" @'
#ifndef LUMPER_NET_H
#define LUMPER_NET_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define NET_MAX_SNAP_ENEMIES 28
#define NET_MAX_SNAP_PICKUPS 16
#define NET_MAX_SNAP_PROJS   36

#define NET_FX_QUEUE_CAP     48
#define NET_FX_TEXT_MAX      24

/* Snapshot player flags */
#define NET_PFLAG_FACING_RIGHT  (1u << 0)
#define NET_PFLAG_DEAD          (1u << 1)
#define NET_PFLAG_AIR_DASH      (1u << 2)
#define NET_PFLAG_WALL_SLIDING  (1u << 3)
#define NET_PFLAG_WALL_DIR_R    (1u << 4)
#define NET_PFLAG_INVULN        (1u << 5)
#define NET_PFLAG_HURT          (1u << 6)
#define NET_PFLAG_DASHING       (1u << 7)

/* Snapshot world flags */
#define NET_WFLAG_BOSS_LOCKED   (1u << 0)
#define NET_WFLAG_BOSS_DEFEATED (1u << 1)

/* Snapshot screen sync states */
#define NET_SCREEN_PLAYING      0u
#define NET_SCREEN_LEVEL_CLEAR  1u
#define NET_SCREEN_GAME_OVER    2u

/* Snapshot enemy/boss flags */
#define NET_EFLAG_FACING_RIGHT  (1u << 0)
#define NET_EFLAG_SHIELDED      (1u << 1)
#define NET_EFLAG_HIT_FLASH     (1u << 2)
#define NET_EFLAG_ON_GROUND     (1u << 3)

typedef struct NetTransport NetTransport;

typedef enum NetRole {
    NET_ROLE_NONE = 0,
    NET_ROLE_HOST,
    NET_ROLE_CLIENT
} NetRole;

typedef enum NetConnState {
    NET_STATE_IDLE = 0,
    NET_STATE_HOSTING_WAIT,
    NET_STATE_CONNECTING,
    NET_STATE_CONNECTED,
    NET_STATE_ERROR
} NetConnState;

typedef enum NetTransportEventType {
    NET_EV_NONE = 0,
    NET_EV_CONNECT,
    NET_EV_DISCONNECT,
    NET_EV_PACKET
} NetTransportEventType;

typedef struct NetTransportEvent {
    NetTransportEventType type;
    uint8_t channel;
    size_t data_len;
    uint8_t data[1400];
} NetTransportEvent;

/* Phase 6C-1: Synchronized Combat FX / SFX / Hit-Frame Events */
typedef enum NetFxType {
    NET_FX_NONE = 0,
    NET_FX_VFX,
    NET_FX_POPTEXT,
    NET_FX_HITFRAME,
    NET_FX_SFX
} NetFxType;

typedef struct NetFxEvent {
    NetFxType type;
    uint8_t subtype; /* VfxKind (VFX) or SfxId (SFX) */
    uint8_t flags;   /* bit0: facing<0 (VFX) | heavy (POPTEXT) | include_invert (HITFRAME) */
    float x;         /* world X */
    float y;         /* world Y */
    float a;         /* strength (HITFRAME) | pitch (SFX) */
    float b;         /* hitstop_sec (HITFRAME) | volume (SFX) */
    char text[NET_FX_TEXT_MAX];
} NetFxEvent;

/* Compact Snapshot PODs (Zero engine/Raylib header dependencies) */
typedef struct NetPlayerSnap {
    float x;
    float y;
    float vx;
    float vy;
    uint8_t hp;
    uint8_t max_hp;
    uint8_t anim;
    uint8_t charge_tier;
    uint8_t charge_pct_u8;
    uint8_t flags;
    float death_timer;
} NetPlayerSnap;

typedef struct NetBossSnap {
    uint8_t type;
    uint8_t state;
    uint16_t hp;
    uint16_t max_hp;
    float x;
    float y;
    uint8_t flags;
    uint8_t pattern_step;
    float state_timer;
} NetBossSnap;

typedef struct NetEnemySnap {
    uint8_t index;
    uint8_t kind;
    uint8_t hp;
    uint8_t max_hp;
    uint8_t flags;
    float x;
    float y;
} NetEnemySnap;

typedef struct NetPickupSnap {
    float x;
    float y;
    uint8_t life_u8;
} NetPickupSnap;

typedef struct NetProjSnap {
    uint8_t kind;
    int8_t owner_slot;
    float x;
    float y;
    float vx;
    float vy;
} NetProjSnap;

typedef struct NetWorldSnap {
    uint32_t tick;
    float stage_time_sec;
    uint8_t level_id;
    uint8_t screen_state;
    uint8_t world_flags;

    NetPlayerSnap players[2];
    NetBossSnap boss;

    uint8_t enemy_count;
    NetEnemySnap enemies[NET_MAX_SNAP_ENEMIES];

    uint8_t pickup_count;
    NetPickupSnap pickups[NET_MAX_SNAP_PICKUPS];

    uint8_t proj_count;
    NetProjSnap projs[NET_MAX_SNAP_PROJS];
} NetWorldSnap;

/* Low-level ENet transport (strictly isolated in src/net/net_transport.c) */
bool net_transport_global_init(void);
void net_transport_global_shutdown(void);
NetTransport *net_transport_create_host(uint16_t port);
NetTransport *net_transport_create_client(const char *ip, uint16_t port);
void net_transport_destroy(NetTransport *t);
bool net_transport_poll(NetTransport *t, NetTransportEvent *out_ev);
bool net_transport_send(NetTransport *t, uint8_t channel, const void *data, size_t len, bool reliable);
void net_transport_flush(NetTransport *t);
uint32_t net_transport_get_rtt_ms(const NetTransport *t);

/* High-level 2-Player Co-op Session */
typedef struct NetSession {
    NetTransport *transport;
    NetRole role;
    NetConnState state;

    bool peer_connected;
    bool handshake_complete;
    bool local_ready;
    bool remote_ready;

    int local_slot;
    int lobby_level;
    uint16_t port;
    char target_ip[32];

    uint32_t rtt_ms;
    uint32_t packets_sent;
    uint32_t packets_recv;
    uint32_t session_seed;

    bool start_game_received;
    int start_level_id;

    /* Phase 6B: Live 60 Hz Input & Snapshot Sync */
    uint32_t local_input_seq;
    uint32_t remote_input_seq;
    uint16_t remote_input_mask;
    bool has_remote_input;

    uint32_t last_snap_tick;
    bool has_new_snap;
    NetWorldSnap latest_snap;

    /* Phase 6C-1: 48-Slot Client FX Ring Buffer */
    NetFxEvent fx_queue[NET_FX_QUEUE_CAP];
    uint32_t fx_head;
    uint32_t fx_tail;
    uint32_t fx_count;

    char status_text[96];
} NetSession;

bool net_session_global_init(void);
void net_session_global_shutdown(void);

void net_session_init(NetSession *s);
void net_session_disconnect(NetSession *s);
bool net_session_start_host(NetSession *s, uint16_t port);
bool net_session_start_client(NetSession *s, const char *ip, uint16_t port);
void net_session_update(NetSession *s);
void net_session_flush(NetSession *s);

void net_session_set_ready(NetSession *s, bool ready);
void net_session_set_level(NetSession *s, int level_id);
bool net_session_host_launch_game(NetSession *s, int level_id);
bool net_session_host_launch_credits(NetSession *s);
bool net_session_consume_start_game(NetSession *s, int *out_level_id);
bool net_session_is_active(const NetSession *s);

/* Phase 6B Gameplay Sync API */
void net_session_reset_gameplay_sync(NetSession *s);
void net_session_send_client_input(NetSession *s, uint16_t input_mask);
uint16_t net_session_get_remote_input_mask(const NetSession *s);
void net_session_send_world_snap(NetSession *s, const NetWorldSnap *snap);
bool net_session_consume_world_snap(NetSession *s, NetWorldSnap *out_snap);

/* Phase 6C-1 Combat FX, SFX, Callouts & Hit-Frame Sync API */
void net_session_emit_vfx(NetSession *s, uint8_t vfx_kind, float x, float y, int facing);
void net_session_emit_poptext(NetSession *s, const char *text, float x, float y, bool heavy);
void net_session_emit_hitframe(NetSession *s,
                               float world_x,
                               float world_y,
                               float strength,
                               bool include_invert,
                               float hitstop_sec);
void net_session_emit_sfx(NetSession *s, uint8_t sfx_id, float pitch, float volume);
bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev);

#endif /* LUMPER_NET_H */
'@

# 3. src/net/net_session.c
Write-Utf8File "src/net/net_session.c" @'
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

bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev) {
    if (!s || !out_ev || s->fx_count == 0u) {
        return false;
    }
    *out_ev = s->fx_queue[s->fx_head];
    s->fx_head = (s->fx_head + 1u) % (uint32_t)NET_FX_QUEUE_CAP;
    s->fx_count--;
    return true;
}
'@

# 4. src/audio/audio.h
Write-Utf8File "src/audio/audio.h" @'
#ifndef LUMPER_AUDIO_H
#define LUMPER_AUDIO_H

#include <raylib.h>
#include <stdbool.h>

struct NetSession;

typedef enum SfxId {
    SFX_UI_MOVE = 0,
    SFX_UI_CONFIRM,
    SFX_UI_CANCEL,
    SFX_UI_PAUSE_OPEN,
    SFX_UI_PAUSE_CLOSE,
    SFX_UI_ERROR,
    SFX_JUMP,
    SFX_WALL_JUMP,
    SFX_DASH,
    SFX_LAND,
    SFX_PLAYER_HURT,
    SFX_BUSTER_SHOT,
    SFX_CHARGE_SHOT,
    SFX_CHARGE_READY,
    SFX_ENEMY_SHOT,
    SFX_EXPLOSION_SMALL,
    SFX_EXPLOSION_BIG,
    SFX_HIT_CONFIRM,
    SFX_HIT_FRAME_HEAVY,
    SFX_PICKUP,
    SFX_STAGE_CLEAR,
    SFX_GAME_OVER,
    SFX_BOSS_DOOR,
    SFX_COUNT
} SfxId;

typedef struct AudioSystem {
    bool ready;
    float master_volume;
    Sound sounds[SFX_COUNT];
    bool loaded[SFX_COUNT];
    struct NetSession *net_broadcast;
} AudioSystem;

void audio_init(AudioSystem *audio);
void audio_shutdown(AudioSystem *audio);
void audio_set_net_broadcast(AudioSystem *audio, struct NetSession *net);
void audio_play_sfx(const AudioSystem *audio, SfxId id);
void audio_play_sfx_pitch(const AudioSystem *audio, SfxId id, float pitch, float volume);

#endif /* LUMPER_AUDIO_H */
'@

# 5. src/audio/audio.c
Write-Utf8File "src/audio/audio.c" @'
#include "audio/audio.h"
#include "net/net.h"

#include <stdint.h>
#include <string.h>

static const char *k_sfx_paths[SFX_COUNT] = {
    "assets/sfx/ui/ui_move.ogg",
    "assets/sfx/ui/ui_confirm.ogg",
    "assets/sfx/ui/ui_cancel.ogg",
    "assets/sfx/ui/ui_pause_open.ogg",
    "assets/sfx/ui/ui_pause_close.ogg",
    "assets/sfx/ui/ui_error.ogg",
    "assets/sfx/digital/jump.ogg",
    "assets/sfx/digital/wall_jump.ogg",
    "assets/sfx/digital/dash.ogg",
    "assets/sfx/impact/land.ogg",
    "assets/sfx/digital/player_hurt.ogg",
    "assets/sfx/scifi/buster_shot.ogg",
    "assets/sfx/scifi/charge_shot.ogg",
    "assets/sfx/digital/charge_ready.ogg",
    "assets/sfx/scifi/enemy_shot.ogg",
    "assets/sfx/scifi/explosion_small.ogg",
    "assets/sfx/scifi/explosion_big.ogg",
    "assets/sfx/impact/hit_confirm.ogg",
    "assets/sfx/impact/hit_frame_heavy.ogg",
    "assets/sfx/digital/pickup.ogg",
    "assets/sfx/digital/stage_clear.ogg",
    "assets/sfx/digital/game_over.ogg",
    "assets/sfx/scifi/boss_door.ogg"
};

static bool audio_should_broadcast_sfx(SfxId id) {
    if (id <= SFX_UI_ERROR || id >= SFX_COUNT) {
        return false;
    }
    /* Stage Clear and Game Over jingles are triggered locally on screen transitions */
    if (id == SFX_STAGE_CLEAR || id == SFX_GAME_OVER) {
        return false;
    }
    return true;
}

void audio_init(AudioSystem *audio) {
    memset(audio, 0, sizeof(*audio));
    audio->master_volume = 0.70f;

    InitAudioDevice();
    if (!IsAudioDeviceReady()) {
        return;
    }

    SetMasterVolume(audio->master_volume);
    audio->ready = true;

    for (int i = 0; i < SFX_COUNT; ++i) {
        if (FileExists(k_sfx_paths[i])) {
            Sound s = LoadSound(k_sfx_paths[i]);
            if (s.frameCount > 0) {
                audio->sounds[i] = s;
                audio->loaded[i] = true;
            }
        }
    }
}

void audio_shutdown(AudioSystem *audio) {
    if (!audio->ready) {
        return;
    }
    for (int i = 0; i < SFX_COUNT; ++i) {
        if (audio->loaded[i]) {
            UnloadSound(audio->sounds[i]);
            audio->loaded[i] = false;
        }
    }
    CloseAudioDevice();
    audio->ready = false;
}

void audio_set_net_broadcast(AudioSystem *audio, struct NetSession *net) {
    if (!audio) return;
    audio->net_broadcast = net;
}

void audio_play_sfx(const AudioSystem *audio, SfxId id) {
    audio_play_sfx_pitch(audio, id, 1.0f, 0.80f);
}

void audio_play_sfx_pitch(const AudioSystem *audio, SfxId id, float pitch, float volume) {
    if (!audio || id < 0 || id >= SFX_COUNT) {
        return;
    }
    if (audio->net_broadcast && audio_should_broadcast_sfx(id)) {
        net_session_emit_sfx(audio->net_broadcast, (uint8_t)id, pitch, volume);
    }
    if (!audio->ready || !audio->loaded[id]) {
        return;
    }
    SetSoundPitch(audio->sounds[id], pitch);
    SetSoundVolume(audio->sounds[id], volume);
    PlaySound(audio->sounds[id]);
}
'@

# 6. src/entities/projectile.h
Write-Utf8File "src/entities/projectile.h" @'
#ifndef LUMPER_PROJECTILE_H
#define LUMPER_PROJECTILE_H

#include "core/assets.h"
#include "levels/level.h"

#include <raylib.h>
#include <stdbool.h>

struct NetSession;

#define MAX_PROJECTILES 80
#define MAX_VFX_BURSTS  64
#define MAX_POP_TEXTS   24

typedef enum ProjectileKind {
    PROJ_PLAYER_PELLET = 0,
    PROJ_PLAYER_CHARGE1,
    PROJ_PLAYER_CHARGE2,
    PROJ_ENEMY_ORB,
    PROJ_ENEMY_SHOCKWAVE,
    PROJ_ENEMY_LASER
} ProjectileKind;

typedef enum VfxKind {
    VFX_MUZZLE = 0,
    VFX_IMPACT,
    VFX_SPARKS,
    VFX_EXPLOSION_SMALL,
    VFX_EXPLOSION_BIG
} VfxKind;

typedef struct Projectile {
    bool active;
    ProjectileKind kind;
    int owner_slot; /* 0/1 for players, -1 for enemies/bosses */
    float x;
    float y;
    float vx;
    float vy;
    float w;
    float h;
    int damage;
    float life;
    float anim_time;
    bool piercing_on_kill;
} Projectile;

typedef struct VfxBurst {
    bool active;
    VfxKind kind;
    float x;
    float y;
    int facing;
    float timer;
    float duration;
} VfxBurst;

typedef struct PopText {
    bool active;
    char text[24];
    float x;
    float y;
    float vy;
    float timer;
    float duration;
    bool heavy;
} PopText;

typedef struct ProjectilePool {
    Projectile items[MAX_PROJECTILES];
    VfxBurst vfx[MAX_VFX_BURSTS];
    PopText popups[MAX_POP_TEXTS];
    struct NetSession *net_broadcast;
} ProjectilePool;

void projectile_pool_init(ProjectilePool *pool);
void projectile_pool_set_net_broadcast(ProjectilePool *pool, struct NetSession *net);
bool projectile_spawn(ProjectilePool *pool,
                      ProjectileKind kind,
                      int owner_slot,
                      float x,
                      float y,
                      float vx,
                      float vy);
int projectile_count_by_owner(const ProjectilePool *pool, int owner_slot, bool pellets_only);
void vfx_spawn(ProjectilePool *pool, VfxKind kind, float x, float y, int facing);
void pop_text_spawn(ProjectilePool *pool, const char *text, float x, float y, bool heavy);

void projectile_pool_update(ProjectilePool *pool, const Level *lvl, float dt);
void projectile_pool_update_fx_only(ProjectilePool *pool, float dt);
void projectile_pool_render(const ProjectilePool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_PROJECTILE_H */
'@

# 7. src/entities/projectile.c
Write-Utf8File "src/entities/projectile.c" @'
#include "entities/projectile.h"
#include "net/net.h"

#include <math.h>
#include <stdint.h>
#include <string.h>

void projectile_pool_init(ProjectilePool *pool) {
    struct NetSession *saved_net = pool->net_broadcast;
    memset(pool, 0, sizeof(*pool));
    pool->net_broadcast = saved_net;
}

void projectile_pool_set_net_broadcast(ProjectilePool *pool, struct NetSession *net) {
    if (!pool) return;
    pool->net_broadcast = net;
}

bool projectile_spawn(ProjectilePool *pool,
                      ProjectileKind kind,
                      int owner_slot,
                      float x,
                      float y,
                      float vx,
                      float vy) {
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (!pool->items[i].active) {
            Projectile *p = &pool->items[i];
            memset(p, 0, sizeof(*p));
            p->active = true;
            p->kind = kind;
            p->owner_slot = owner_slot;
            p->vx = vx;
            p->vy = vy;

            switch (kind) {
                case PROJ_PLAYER_CHARGE2:
                    p->w = 22.0f;
                    p->h = 14.0f;
                    p->damage = 8;
                    p->life = 1.15f;
                    p->piercing_on_kill = true;
                    break;
                case PROJ_PLAYER_CHARGE1:
                    p->w = 14.0f;
                    p->h = 8.0f;
                    p->damage = 3;
                    p->life = 0.95f;
                    break;
                case PROJ_ENEMY_SHOCKWAVE:
                    p->w = 14.0f;
                    p->h = 12.0f;
                    p->damage = 4;
                    p->life = 2.40f;
                    break;
                case PROJ_ENEMY_LASER:
                    p->w = 18.0f;
                    p->h = 6.0f;
                    p->damage = 4;
                    p->life = 2.20f;
                    break;
                case PROJ_ENEMY_ORB:
                    p->w = 7.0f;
                    p->h = 7.0f;
                    p->damage = 3;
                    p->life = 2.40f;
                    break;
                case PROJ_PLAYER_PELLET:
                default:
                    p->w = 8.0f;
                    p->h = 5.0f;
                    p->damage = 1;
                    p->life = 0.72f;
                    break;
            }

            p->x = x - p->w * 0.5f;
            p->y = y - p->h * 0.5f;
            return true;
        }
    }
    return false;
}

int projectile_count_by_owner(const ProjectilePool *pool, int owner_slot, bool pellets_only) {
    int count = 0;
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        const Projectile *p = &pool->items[i];
        if (!p->active || p->owner_slot != owner_slot) continue;
        if (pellets_only && p->kind != PROJ_PLAYER_PELLET) continue;
        count++;
    }
    return count;
}

void vfx_spawn(ProjectilePool *pool, VfxKind kind, float x, float y, int facing) {
    if (!pool) return;

    if (pool->net_broadcast) {
        net_session_emit_vfx(pool->net_broadcast, (uint8_t)kind, x, y, facing);
    }

    for (int i = 0; i < MAX_VFX_BURSTS; ++i) {
        if (!pool->vfx[i].active) {
            VfxBurst *v = &pool->vfx[i];
            v->active = true;
            v->kind = kind;
            v->x = x;
            v->y = y;
            v->facing = (facing < 0) ? -1 : 1;
            v->timer = 0.0f;
            switch (kind) {
                case VFX_MUZZLE:          v->duration = 0.10f; break;
                case VFX_IMPACT:          v->duration = 0.22f; break;
                case VFX_SPARKS:          v->duration = 0.20f; break;
                case VFX_EXPLOSION_SMALL: v->duration = 0.34f; break;
                case VFX_EXPLOSION_BIG:   v->duration = 0.48f; break;
                default:                  v->duration = 0.20f; break;
            }
            return;
        }
    }
}

void pop_text_spawn(ProjectilePool *pool, const char *text, float x, float y, bool heavy) {
    if (!pool || !text) return;

    if (pool->net_broadcast) {
        net_session_emit_poptext(pool->net_broadcast, text, x, y, heavy);
    }

    int slot = -1;
    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        if (!pool->popups[i].active) {
            slot = i;
            break;
        }
    }
    if (slot < 0) {
        slot = 0;
    }

    PopText *pt = &pool->popups[slot];
    memset(pt, 0, sizeof(*pt));
    pt->active = true;
    size_t len = strlen(text);
    if (len >= sizeof(pt->text)) {
        len = sizeof(pt->text) - 1;
    }
    memcpy(pt->text, text, len);
    pt->text[len] = '\0';
    pt->x = x;
    pt->y = y;
    pt->vy = heavy ? -46.0f : -34.0f;
    pt->timer = 0.0f;
    pt->duration = heavy ? 0.85f : 0.62f;
    pt->heavy = heavy;
}

static void update_transient_fx(ProjectilePool *pool, float dt) {
    for (int i = 0; i < MAX_VFX_BURSTS; ++i) {
        VfxBurst *v = &pool->vfx[i];
        if (!v->active) continue;
        v->timer += dt;
        if (v->timer >= v->duration) {
            v->active = false;
        }
    }

    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        PopText *pt = &pool->popups[i];
        if (!pt->active) continue;
        pt->timer += dt;
        pt->y += pt->vy * dt;
        pt->vy *= 0.90f;
        if (pt->timer >= pt->duration) {
            pt->active = false;
        }
    }
}

void projectile_pool_update(ProjectilePool *pool, const Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        Projectile *p = &pool->items[i];
        if (!p->active) continue;

        p->x += p->vx * dt;
        p->y += p->vy * dt;
        p->life -= dt;
        p->anim_time += dt;

        if (p->life <= 0.0f) {
            p->active = false;
            continue;
        }

        float cx = p->x + p->w * 0.5f;
        float cy = p->y + p->h * 0.5f;
        int tx = (int)floorf(cx / ts);
        int ty = (int)floorf(cy / ts);
        if (level_is_solid(lvl, tx, ty)) {
            int dir = (p->vx >= 0.0f) ? 1 : -1;
            vfx_spawn(pool, (p->kind == PROJ_PLAYER_CHARGE2) ? VFX_EXPLOSION_SMALL : VFX_IMPACT, cx, cy, dir);
            p->active = false;
        }
    }

    update_transient_fx(pool, dt);
}

void projectile_pool_update_fx_only(ProjectilePool *pool, float dt) {
    if (!pool) return;

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (pool->items[i].active) {
            pool->items[i].anim_time += dt;
        }
    }

    update_transient_fx(pool, dt);
}

void projectile_pool_render(const ProjectilePool *pool, const Assets *assets, Vector2 cam_pos) {
    /* 1. Active Projectiles */
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        const Projectile *p = &pool->items[i];
        if (!p->active) continue;

        float sx = p->x - cam_pos.x;
        float sy = p->y - cam_pos.y;
        int dir = (p->vx < 0.0f) ? -1 : 1;

        if (p->kind == PROJ_PLAYER_CHARGE2) {
            float pulse = 0.85f + 0.15f * sinf(p->anim_time * 42.0f);
            float cx = sx + p->w * 0.5f;
            float cy = sy + p->h * 0.5f;

            DrawEllipse((int)cx, (int)cy, 14.0f * pulse, 9.0f * pulse, Fade((Color){ 56, 220, 255, 255 }, 0.45f));
            DrawEllipse((int)(cx - (float)dir * 4.0f), (int)cy, 11.0f, 6.5f, (Color){ 90, 235, 255, 240 });
            DrawEllipse((int)(cx + (float)dir * 2.0f), (int)cy, 8.0f, 4.5f, WHITE);

            if (assets_has_texture(assets, TEX_PROJ_RPG)) {
                Texture2D tex = assets_get_texture(assets, TEX_PROJ_RPG);
                int f = ((int)(p->anim_time * 18.0f)) % 3;
                Rectangle src = { (float)(f * 16), 0.0f, (dir < 0) ? -16.0f : 16.0f, 16.0f };
                Rectangle dst = { floorf(cx - 10.0f), floorf(cy - 8.0f), 20.0f, 16.0f };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, (Color){ 160, 250, 255, 255 });
            }
        } else if (p->kind == PROJ_PLAYER_CHARGE1) {
            float cx = sx + p->w * 0.5f;
            float cy = sy + p->h * 0.5f;
            DrawEllipse((int)cx, (int)cy, 9.0f, 5.5f, Fade((Color){ 64, 210, 255, 255 }, 0.55f));
            DrawEllipse((int)cx, (int)cy, 6.5f, 3.5f, (Color){ 255, 240, 120, 255 });
            DrawEllipse((int)(cx + (float)dir * 1.5f), (int)cy, 4.0f, 2.0f, WHITE);
        } else if (p->kind == PROJ_ENEMY_SHOCKWAVE) {
            float pulse = 0.8f + 0.2f * sinf(p->anim_time * 32.0f);
            DrawRectangle((int)sx, (int)(sy + 2.0f), (int)p->w, (int)(p->h - 2.0f), Fade((Color){ 255, 110, 40, 255 }, 0.75f * pulse));
            DrawTriangle(
                (Vector2){ sx + p->w * 0.5f, sy - 2.0f },
                (Vector2){ sx, sy + p->h },
                (Vector2){ sx + p->w, sy + p->h },
                (Color){ 255, 215, 70, 255 }
            );
            DrawRectangle((int)sx + 3, (int)sy + 6, (int)p->w - 6, 4, WHITE);
        } else if (p->kind == PROJ_ENEMY_LASER) {
            DrawRectangle((int)sx - 1, (int)sy - 1, (int)p->w + 2, (int)p->h + 2, Fade((Color){ 255, 50, 90, 255 }, 0.55f));
            DrawRectangle((int)sx, (int)sy, (int)p->w, (int)p->h, (Color){ 255, 70, 105, 255 });
            DrawRectangle((int)sx + 2, (int)sy + 2, (int)p->w - 4, 2, WHITE);
        } else if (p->kind == PROJ_ENEMY_ORB) {
            float cx = sx + p->w * 0.5f;
            float cy = sy + p->h * 0.5f;
            DrawCircle((int)cx, (int)cy, 4.5f, Fade((Color){ 255, 65, 85, 255 }, 0.50f));
            DrawCircle((int)cx, (int)cy, 3.0f, (Color){ 255, 110, 80, 255 });
            DrawCircle((int)cx, (int)cy, 1.5f, (Color){ 255, 245, 200, 255 });
        } else {
            if (assets_has_texture(assets, TEX_PROJ_BULLETS)) {
                Texture2D tex = assets_get_texture(assets, TEX_PROJ_BULLETS);
                int f = ((int)(p->anim_time * 18.0f)) % 3;
                Rectangle src = { (float)(f * 8), 0.0f, (dir < 0) ? -8.0f : 8.0f, 8.0f };
                Rectangle dst = { floorf(sx - 1.0f), floorf(sy - 1.5f), 10.0f, 8.0f };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, (Color){ 255, 240, 110, 255 });
            } else {
                DrawRectangle((int)sx, (int)sy, (int)p->w, (int)p->h, GOLD);
                DrawRectangle((int)sx + 1, (int)sy + 1, (int)p->w - 2, (int)p->h - 2, WHITE);
            }
        }
    }

    /* 2. Transient Combat VFX Bursts */
    for (int i = 0; i < MAX_VFX_BURSTS; ++i) {
        const VfxBurst *v = &pool->vfx[i];
        if (!v->active) continue;

        float t = v->timer / v->duration;
        if (t > 0.999f) t = 0.999f;
        float sx = v->x - cam_pos.x;
        float sy = v->y - cam_pos.y;

        TextureAssetId tid = TEX_VFX_BULLET_IMPACTS;
        int frames = 10;
        int fw = 8;
        int fh = 8;
        float draw_sz = 12.0f;
        Color tint = WHITE;

        switch (v->kind) {
            case VFX_MUZZLE:
                tid = TEX_VFX_MUZZLE_FLASHES;
                frames = 4; fw = 8; fh = 8; draw_sz = 12.0f;
                tint = (Color){ 255, 245, 160, 255 };
                break;
            case VFX_IMPACT:
                tid = TEX_VFX_BULLET_IMPACTS;
                frames = 10; fw = 8; fh = 8; draw_sz = 12.0f;
                break;
            case VFX_SPARKS:
                tid = TEX_VFX_HIT_SPARKS;
                frames = 6; fw = 8; fh = 8; draw_sz = 16.0f;
                tint = (Color){ 120, 245, 255, 255 };
                break;
            case VFX_EXPLOSION_SMALL:
                tid = TEX_VFX_EXPLOSION_SMALL;
                frames = 9; fw = 24; fh = 24; draw_sz = 26.0f;
                break;
            case VFX_EXPLOSION_BIG:
                tid = TEX_VFX_EXPLOSION_BIG;
                frames = 11; fw = 32; fh = 32; draw_sz = 40.0f;
                break;
            default:
                break;
        }

        if (assets_has_texture(assets, tid)) {
            Texture2D tex = assets_get_texture(assets, tid);
            int f = (int)(t * (float)frames);
            if (f >= frames) f = frames - 1;
            Rectangle src = {
                (float)(f * fw),
                0.0f,
                (v->facing < 0) ? -(float)fw : (float)fw,
                (float)fh
            };
            Rectangle dst = {
                floorf(sx - draw_sz * 0.5f),
                floorf(sy - draw_sz * 0.5f),
                draw_sz,
                draw_sz
            };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else {
            DrawCircle((int)sx, (int)sy, (draw_sz * 0.35f) * (1.0f - t), Fade(GOLD, 1.0f - t));
        }
    }

    /* 3. Flashing Arcade Kill Callout Texts */
    static const Color k_heavy_flash[4] = {
        { 255, 230,  60, 255 },
        { 255, 255, 255, 255 },
        {  72, 245, 255, 255 },
        { 255,  72, 115, 255 }
    };
    static const Color k_light_flash[2] = {
        { 255, 240, 110, 255 },
        { 255, 255, 255, 255 }
    };

    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        const PopText *pt = &pool->popups[i];
        if (!pt->active) continue;

        float t = pt->timer / pt->duration;
        float alpha = (t < 0.72f) ? 1.0f : (1.0f - (t - 0.72f) / 0.28f);
        if (alpha < 0.0f) alpha = 0.0f;

        int font_sz = pt->heavy ? 12 : 10;
        int tw = assets_measure_text(assets, pt->text, font_sz);
        int jx = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int jy = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int px = (int)floorf(pt->x - cam_pos.x) - tw / 2 + jx;
        int py = (int)floorf(pt->y - cam_pos.y) + jy;

        Color fg = pt->heavy
                       ? k_heavy_flash[((int)(pt->timer * 26.0f)) % 4]
                       : k_light_flash[((int)(pt->timer * 20.0f)) % 2];
        Color outline = Fade(BLACK, alpha);
        Color main_col = Fade(fg, alpha);

        assets_draw_text(assets, pt->text, px - 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px + 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py - 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py + 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py,     font_sz, main_col);
    }
}
'@

# 8. src/render/shaders.h
Write-Utf8File "src/render/shaders.h" @'
#ifndef LUMPER_SHADERS_H
#define LUMPER_SHADERS_H

#include <raylib.h>
#include <stdbool.h>

struct NetSession;

typedef struct ShaderSystem {
    Shader hit_frame;
    bool loaded;

    int loc_invert;
    int loc_chroma;
    int loc_flash;
    int loc_center;
    int loc_resolution;

    /* Active impact & hit-stop timers */
    float invert_timer;
    float chroma_timer;
    float chroma_duration;
    float chroma_strength;
    float flash_timer;
    float flash_duration;
    float hitstop_timer;
    Vector2 impact_uv;

    /* Phase 6C-1: Host broadcast binding */
    struct NetSession *net_broadcast;
    const Vector2 *cam_pos_ref;
} ShaderSystem;

bool shaders_init(ShaderSystem *s);
void shaders_shutdown(ShaderSystem *s);
void shaders_reset(ShaderSystem *s);
void shaders_set_net_broadcast(ShaderSystem *s, struct NetSession *net, const Vector2 *cam_pos_ref);

/* Trigger full-screen impact inversion, radial chromatic burst, and combat hit-stop */
void shaders_trigger_hit_frame(ShaderSystem *s,
                               Vector2 virtual_pos,
                               float strength,
                               bool include_invert,
                               float hitstop_sec);

void shaders_update(ShaderSystem *s, float dt);
bool shaders_in_hitstop(const ShaderSystem *s);

const Shader *shaders_get_post_shader(const ShaderSystem *s);

#endif /* LUMPER_SHADERS_H */
'@

# 9. src/render/shaders.c
Write-Utf8File "src/render/shaders.c" @'
#include "render/shaders.h"
#include "core/config.h"
#include "net/net.h"

#include <stddef.h>
#include <string.h>

bool shaders_init(ShaderSystem *s) {
    memset(s, 0, sizeof(*s));
    s->impact_uv = (Vector2){ 0.5f, 0.5f };

    if (!FileExists("assets/shaders/hit_frame.fs")) {
        return false;
    }

    s->hit_frame = LoadShader(NULL, "assets/shaders/hit_frame.fs");
    if (s->hit_frame.id == 0) {
        return false;
    }

    s->loaded         = true;
    s->loc_invert     = GetShaderLocation(s->hit_frame, "u_invert");
    s->loc_chroma     = GetShaderLocation(s->hit_frame, "u_chroma");
    s->loc_flash      = GetShaderLocation(s->hit_frame, "u_flash");
    s->loc_center     = GetShaderLocation(s->hit_frame, "u_center");
    s->loc_resolution = GetShaderLocation(s->hit_frame, "u_resolution");

    float res[2] = { (float)LUMPER_VIRTUAL_WIDTH, (float)LUMPER_VIRTUAL_HEIGHT };
    if (s->loc_resolution >= 0) {
        SetShaderValue(s->hit_frame, s->loc_resolution, res, SHADER_UNIFORM_VEC2);
    }
    return true;
}

void shaders_shutdown(ShaderSystem *s) {
    if (s->loaded && s->hit_frame.id > 0) {
        UnloadShader(s->hit_frame);
        s->hit_frame.id = 0;
        s->loaded = false;
    }
}

void shaders_reset(ShaderSystem *s) {
    s->invert_timer = 0.0f;
    s->chroma_timer = 0.0f;
    s->chroma_duration = 0.0f;
    s->chroma_strength = 0.0f;
    s->flash_timer = 0.0f;
    s->flash_duration = 0.0f;
    s->hitstop_timer = 0.0f;
}

void shaders_set_net_broadcast(ShaderSystem *s, struct NetSession *net, const Vector2 *cam_pos_ref) {
    if (!s) return;
    s->net_broadcast = net;
    s->cam_pos_ref = cam_pos_ref;
}

void shaders_trigger_hit_frame(ShaderSystem *s,
                               Vector2 virtual_pos,
                               float strength,
                               bool include_invert,
                               float hitstop_sec) {
    if (!s) return;

    if (s->net_broadcast) {
        float wx = virtual_pos.x + (s->cam_pos_ref ? s->cam_pos_ref->x : 0.0f);
        float wy = virtual_pos.y + (s->cam_pos_ref ? s->cam_pos_ref->y : 0.0f);
        net_session_emit_hitframe(s->net_broadcast, wx, wy, strength, include_invert, hitstop_sec);
    }

    float ux = virtual_pos.x / (float)LUMPER_VIRTUAL_WIDTH;
    float uy = 1.0f - (virtual_pos.y / (float)LUMPER_VIRTUAL_HEIGHT);
    if (ux < 0.05f) ux = 0.05f;
    if (ux > 0.95f) ux = 0.95f;
    if (uy < 0.05f) uy = 0.05f;
    if (uy > 0.95f) uy = 0.95f;
    s->impact_uv = (Vector2){ ux, uy };

    if (include_invert) {
        /* ~3 crisp frames (48ms) of stark impact inversion inside the hit-stop window */
        if (s->invert_timer < 0.048f) {
            s->invert_timer = 0.048f;
        }
    }

    float c_dur = 0.28f * strength;
    if (c_dur > s->chroma_timer) {
        s->chroma_timer = c_dur;
        s->chroma_duration = c_dur;
    }
    if (strength > s->chroma_strength) {
        s->chroma_strength = strength;
    }

    float f_dur = 0.090f * strength;
    if (f_dur > s->flash_timer) {
        s->flash_timer = f_dur;
        s->flash_duration = f_dur;
    }

    if (hitstop_sec > s->hitstop_timer) {
        s->hitstop_timer = hitstop_sec;
    }
}

void shaders_update(ShaderSystem *s, float dt) {
    if (!s) return;

    if (s->invert_timer > 0.0f) {
        s->invert_timer -= dt;
        if (s->invert_timer < 0.0f) s->invert_timer = 0.0f;
    }
    if (s->chroma_timer > 0.0f) {
        s->chroma_timer -= dt;
        if (s->chroma_timer <= 0.0f) {
            s->chroma_timer = 0.0f;
            s->chroma_strength = 0.0f;
        }
    }
    if (s->flash_timer > 0.0f) {
        s->flash_timer -= dt;
        if (s->flash_timer < 0.0f) s->flash_timer = 0.0f;
    }
    if (s->hitstop_timer > 0.0f) {
        s->hitstop_timer -= dt;
        if (s->hitstop_timer < 0.0f) s->hitstop_timer = 0.0f;
    }

    if (!s->loaded) return;

    float inv_val = (s->invert_timer > 0.0f) ? 1.0f : 0.0f;
    float chr_val = 0.0f;
    if (s->chroma_timer > 0.0f && s->chroma_duration > 0.0f) {
        float t = s->chroma_timer / s->chroma_duration;
        chr_val = t * t * s->chroma_strength;
    }
    float fls_val = 0.0f;
    if (s->flash_timer > 0.0f && s->flash_duration > 0.0f) {
        fls_val = s->flash_timer / s->flash_duration;
    }

    float center[2] = { s->impact_uv.x, s->impact_uv.y };
    if (s->loc_invert >= 0) SetShaderValue(s->hit_frame, s->loc_invert, &inv_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_chroma >= 0) SetShaderValue(s->hit_frame, s->loc_chroma, &chr_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_flash  >= 0) SetShaderValue(s->hit_frame, s->loc_flash,  &fls_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_center >= 0) SetShaderValue(s->hit_frame, s->loc_center, center,   SHADER_UNIFORM_VEC2);
}

bool shaders_in_hitstop(const ShaderSystem *s) {
    return (s != NULL && s->hitstop_timer > 0.0f);
}

const Shader *shaders_get_post_shader(const ShaderSystem *s) {
    if (!s || !s->loaded) return NULL;
    if (s->invert_timer > 0.0f || s->chroma_timer > 0.0f || s->flash_timer > 0.0f) {
        return &s->hit_frame;
    }
    return NULL;
}
'@

# 10. src/core/game_state.c
$gameStateCode = @'
#include "core/game_state.h"
#include "net/net_protocol.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

int game_state_local_slot(const GameState *gs) {
    return (gs->session_mode == SESSION_ONLINE_CLIENT) ? 1 : 0;
}

static void snap_camera_to_local_player(GameState *gs) {
    int slot = game_state_local_slot(gs);
    const Player *p = &gs->players[slot];

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float tx = p->body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.42f;
    float ty = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.55f;

    if (tx < 0.0f) tx = 0.0f;
    if (tx > max_x) tx = max_x;
    if (ty < 0.0f) ty = 0.0f;
    if (ty > max_y) ty = max_y;

    gs->cam_pos = (Vector2){ tx, ty };
}

static void update_camera(GameState *gs, float dt) {
    int slot = game_state_local_slot(gs);
    const Player *p = &gs->players[slot];

    /* If local player died in Co-op while teammate is still alive, watch teammate */
    if (game_state_is_online(gs) && player_death_anim_done(p) && !gs->players[1 - slot].dead) {
        p = &gs->players[1 - slot];
    }

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float target_x, target_y;
    if (gs->level.boss_door_locked && gs->level.boss_door_x > 0) {
        target_x = (float)(gs->level.boss_door_x * gs->level.tile_size);
        target_y = max_y;
    } else if (p->dead) {
        target_x = p->body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.5f;
        target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.5f;
    } else {
        float lookahead = (float)p->facing * 36.0f;
        target_x = p->body.x + lookahead - (float)LUMPER_VIRTUAL_WIDTH * 0.45f;
        target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.54f;
    }

    if (target_x < 0.0f) target_x = 0.0f;
    if (target_x > max_x) target_x = max_x;
    if (target_y < 0.0f) target_y = 0.0f;
    if (target_y > max_y) target_y = max_y;

    float smooth = 1.0f - expf(-9.0f * dt);
    gs->cam_pos.x += (target_x - gs->cam_pos.x) * smooth;
    gs->cam_pos.y += (target_y - gs->cam_pos.y) * smooth;
}

static void setup_current_level(GameState *gs) {
    gs->world_tick = 0;
    gs->stage_time_sec = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    gs->prev_remote_mask = 0;

    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }

    level_load(&gs->level, gs->current_level);
    projectile_pool_init(&gs->projectiles);
    projectile_pool_set_net_broadcast(
        &gs->projectiles,
        (gs->session_mode == SESSION_ONLINE_HOST) ? gs->net : NULL);
    enemy_pool_populate_level(&gs->enemies, &gs->level);
    player_init(&gs->players[0], 0, gs->level.spawn_p1);
    player_init(&gs->players[1], 1, gs->level.spawn_p2);
    snap_camera_to_local_player(gs);
}

void game_state_init(GameState *gs,
                     const Assets *assets,
                     const AudioSystem *audio,
                     ShaderSystem *shaders,
                     NetSession *net) {
    memset(gs, 0, sizeof(*gs));
    gs->assets = assets;
    gs->audio = audio;
    gs->shaders = shaders;
    gs->net = net;
    gs->screen = SCREEN_START_MENU;
    gs->session_mode = SESSION_OFFLINE_SOLO;
    gs->current_level = 1;

    menu_start_init(&gs->start_menu);
    lobby_init(&gs->lobby);
    menu_pause_init(&gs->pause_menu);
    scene_credits_init(&gs->credits);
    setup_current_level(gs);
}

bool game_state_is_online(const GameState *gs) {
    return gs->session_mode == SESSION_ONLINE_HOST ||
           gs->session_mode == SESSION_ONLINE_CLIENT;
}

const char *game_state_level_name(const GameState *gs) {
    return gs->level.name;
}

void game_state_enter_screen(GameState *gs, GameScreen next_screen) {
    if (next_screen == SCREEN_START_MENU && gs->net) {
        net_session_disconnect(gs->net);
    }
    gs->screen = next_screen;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }
}

void game_state_start_campaign(GameState *gs, GameSessionMode mode, int level_id) {
    if (level_id < 1) level_id = 1;
    if (level_id > LUMPER_TOTAL_LEVELS) level_id = LUMPER_TOTAL_LEVELS;

    gs->session_mode = mode;
    gs->current_level = level_id;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    setup_current_level(gs);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs);
    if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
        net_session_host_launch_game(gs->net, gs->current_level);
    }
}

/* Pack Host's authoritative world into a single MTU-safe snapshot packet and flush */
static void host_broadcast_world_snap(GameState *gs, uint8_t screen_state) {
    if (!gs->net || !gs->net->peer_connected) return;

    NetWorldSnap snap;
    memset(&snap, 0, sizeof(snap));

    snap.tick           = (uint32_t)gs->world_tick;
    snap.stage_time_sec = gs->stage_time_sec;
    snap.level_id       = (uint8_t)gs->current_level;
    snap.screen_state   = screen_state;

    uint8_t wf = 0u;
    if (gs->level.boss_door_locked) wf |= NET_WFLAG_BOSS_LOCKED;
    if (gs->level.boss_defeated)    wf |= NET_WFLAG_BOSS_DEFEATED;
    snap.world_flags = wf;

    player_pack_net_snap(&gs->players[0], &snap.players[0]);
    player_pack_net_snap(&gs->players[1], &snap.players[1]);
    enemy_pool_pack_net_snap(&gs->enemies, &snap);

    uint8_t prc = 0;
    for (int i = 0; i < MAX_PROJECTILES && prc < NET_MAX_SNAP_PROJS; ++i) {
        const Projectile *pr = &gs->projectiles.items[i];
        if (!pr->active) continue;
        NetProjSnap *np = &snap.projs[prc++];
        np->kind       = (uint8_t)pr->kind;
        np->owner_slot = (int8_t)pr->owner_slot;
        np->x          = pr->x;
        np->y          = pr->y;
        np->vx         = pr->vx;
        np->vy         = pr->vy;
    }
    snap.proj_count = prc;

    net_session_send_world_snap(gs->net, &snap);
    net_session_flush(gs->net);
}

/* Drain synchronized Host VFX, Callouts, SFX & Hit-Frame Shader events on Client */
static void client_drain_fx_events(GameState *gs, const InputState *in, Renderer *renderer) {
    if (!gs->net) return;
    (void)renderer;

    NetFxEvent ev;
    while (net_session_pop_fx_event(gs->net, &ev)) {
        switch (ev.type) {
            case NET_FX_VFX:
                if (ev.subtype <= (uint8_t)VFX_EXPLOSION_BIG) {
                    vfx_spawn(&gs->projectiles,
                              (VfxKind)ev.subtype,
                              ev.x,
                              ev.y,
                              (ev.flags & 1u) ? -1 : 1);
                }
                break;

            case NET_FX_POPTEXT:
                pop_text_spawn(&gs->projectiles,
                               ev.text,
                               ev.x,
                               ev.y,
                               (ev.flags & 1u) != 0);
                break;

            case NET_FX_HITFRAME: {
                float strength = ev.a;
                if (strength < 0.1f) strength = 0.1f;
                if (strength > 2.0f) strength = 2.0f;
                float hitstop = ev.b;
                if (hitstop < 0.0f) hitstop = 0.0f;
                if (hitstop > 0.25f) hitstop = 0.25f;
                bool inv = (ev.flags & 1u) != 0;

                /* Project Host world impact into Client's local camera viewport */
                Vector2 vpos = { ev.x - gs->cam_pos.x, ev.y - gs->cam_pos.y };
                shaders_trigger_hit_frame(gs->shaders, vpos, strength, inv, hitstop);

                /*__CLIENT_SHAKE_HOOK__*/
                input_trigger_rumble(in,
                                     inv ? 0.78f : 0.38f,
                                     inv ? 0.60f : 0.28f,
                                     inv ? 0.14f : 0.08f);
                break;
            }

            case NET_FX_SFX:
                if (ev.subtype < (uint8_t)SFX_COUNT) {
                    float pitch = ev.a;
                    float vol = ev.b;
                    if (pitch < 0.25f) pitch = 0.25f;
                    if (pitch > 3.0f)  pitch = 3.0f;
                    if (vol < 0.0f)    vol = 0.0f;
                    if (vol > 1.5f)    vol = 1.5f;
                    audio_play_sfx_pitch(gs->audio, (SfxId)ev.subtype, pitch, vol);
                }
                break;

            case NET_FX_NONE:
            default:
                break;
        }
    }
}

/* Apply Host snapshot cleanly on the Client */
static void client_apply_world_snap(GameState *gs, const NetWorldSnap *snap, Renderer *renderer) {
    if ((int)snap->level_id >= 1 && (int)snap->level_id <= LUMPER_TOTAL_LEVELS &&
        (int)snap->level_id != gs->current_level) {
        gs->current_level = (int)snap->level_id;
        setup_current_level(gs);
    }

    gs->world_tick     = (uint64_t)snap->tick;
    gs->stage_time_sec = snap->stage_time_sec;
    gs->level.boss_door_locked = (snap->world_flags & NET_WFLAG_BOSS_LOCKED) != 0;
    gs->level.boss_defeated    = (snap->world_flags & NET_WFLAG_BOSS_DEFEATED) != 0;

    /* Pass NULL audio here: Phase 6C-1 streams authoritative SFX via NET_PKT_FX_EVENT */
    player_apply_net_snap(&gs->players[0], &snap->players[0], NULL);
    player_apply_net_snap(&gs->players[1], &snap->players[1], NULL);
    enemy_pool_apply_net_snap(&gs->enemies, snap, NULL);

    /* Apply active projectiles */
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (i < (int)snap->proj_count) {
            Projectile *pr = &gs->projectiles.items[i];
            const NetProjSnap *np = &snap->projs[i];
            bool fresh = (!pr->active || (uint8_t)pr->kind != np->kind);
            pr->active     = true;
            pr->kind       = (ProjectileKind)np->kind;
            pr->owner_slot = (int)np->owner_slot;
            pr->x          = np->x;
            pr->y          = np->y;
            pr->vx         = np->vx;
            pr->vy         = np->vy;
            if (fresh) {
                pr->anim_time = 0.0f;
            }
            switch (pr->kind) {
                case PROJ_PLAYER_CHARGE2:  pr->w = 22.0f; pr->h = 14.0f; break;
                case PROJ_PLAYER_CHARGE1:  pr->w = 14.0f; pr->h = 8.0f;  break;
                case PROJ_ENEMY_SHOCKWAVE: pr->w = 14.0f; pr->h = 12.0f; break;
                case PROJ_ENEMY_LASER:     pr->w = 18.0f; pr->h = 6.0f;  break;
                case PROJ_ENEMY_ORB:       pr->w = 7.0f;  pr->h = 7.0f;  break;
                default:                   pr->w = 8.0f;  pr->h = 5.0f;  break;
            }
        } else {
            gs->projectiles.items[i].active = false;
        }
    }

    if (snap->screen_state == NET_SCREEN_LEVEL_CLEAR && gs->screen == SCREEN_PLAYING) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
    } else if (snap->screen_state == NET_SCREEN_GAME_OVER && gs->screen == SCREEN_PLAYING) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
    }
}

/* Check if Host reliably sent a stage change / restart / credits launch */
static bool check_client_host_launch(GameState *gs, Renderer *renderer) {
    if (gs->session_mode != SESSION_ONLINE_CLIENT || !gs->net) {
        return false;
    }
    int next_lvl = 1;
    if (!net_session_consume_start_game(gs->net, &next_lvl)) {
        return false;
    }
    renderer_reset_shake(renderer);
    audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
    if (next_lvl == (int)LUMPER_NET_LEVEL_CREDITS) {
        scene_credits_reset(&gs->credits);
        game_state_enter_screen(gs, SCREEN_CREDITS);
    } else {
        game_state_start_campaign(gs, SESSION_ONLINE_CLIENT, next_lvl);
    }
    return true;
}

static void update_playing_client(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (check_client_host_launch(gs, renderer)) {
        return;
    }

    /* 1. Stream P2 local inputs to Host at 60 Hz (zeroed while Pause Menu is open) */
    uint16_t send_mask = (!gs->pause_menu_open && !gs->players[1].dead)
                             ? input_get_tick_mask(in)
                             : 0u;
    net_session_send_client_input(gs->net, send_mask);
    net_session_flush(gs->net);

    /* 2. Apply latest authoritative snapshot from Host */
    NetWorldSnap snap;
    if (net_session_consume_world_snap(gs->net, &snap)) {
        client_apply_world_snap(gs, &snap, renderer);
        if (gs->screen != SCREEN_PLAYING) {
            return;
        }
    }

    /* 3. Drain synchronized combat FX, callouts, SFX & Hit-Frame Shader events */
    client_drain_fx_events(gs, in, renderer);

    /* 4. Advance local animations & transient FX unless frozen in Hit-Stop */
    if (!shaders_in_hitstop(gs->shaders)) {
        player_update_client_visuals(&gs->players[0], dt);
        player_update_client_visuals(&gs->players[1], dt);
        enemy_pool_update_client_visuals(&gs->enemies, dt);
        projectile_pool_update_fx_only(&gs->projectiles, dt);
        update_camera(gs, dt);
    }
}

static void update_playing(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    int local_slot = game_state_local_slot(gs);

    if (!gs->pause_menu_open) {
        if (input_is_pressed(in, INPUT_PAUSE) && !gs->players[local_slot].dead) {
            gs->pause_menu_open = true;
            menu_pause_reset(&gs->pause_menu);
            audio_play_sfx(gs->audio, SFX_UI_PAUSE_OPEN);
            input_trigger_rumble(in, 0.20f, 0.20f, 0.05f);
        }
    } else {
        menu_pause_update(gs, in, renderer, dt);
        if (gs->screen != SCREEN_PLAYING || gs->quit_requested) {
            renderer_reset_shake(renderer);
            return;
        }
    }

    bool online = game_state_is_online(gs);

    /* Online mode NEVER freezes simulation while Pause Menu is open */
    gs->sim_paused = (gs->pause_menu_open && !online);
    if (gs->sim_paused) {
        return;
    }

    /* Client branch: streams inputs + applies Host snapshots & FX */
    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        update_playing_client(gs, in, renderer, dt);
        return;
    }

    /* Host & Solo branch: authoritative 60 Hz simulation */
    if (shaders_in_hitstop(gs->shaders)) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_PLAYING);
        }
        return;
    }

    gs->world_tick++;
    gs->stage_time_sec += dt;

    bool accept_p1 = (!gs->pause_menu_open && !gs->players[0].dead);
    int active_players = online ? 2 : 1;

    if (accept_p1 && IsKeyPressed(KEY_F7) && gs->level.boss_door_x > 0 && !gs->level.boss_door_locked) {
        gs->players[0].body.x = (float)((gs->level.boss_door_x - 2) * LUMPER_TILE_SIZE);
        gs->players[0].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
        gs->players[0].body.vx = 0.0f;
        gs->players[0].body.vy = 0.0f;
        if (online && !gs->players[1].dead) {
            gs->players[1].body.x = (float)((gs->level.boss_door_x - 3) * LUMPER_TILE_SIZE);
            gs->players[1].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
            gs->players[1].body.vx = 0.0f;
            gs->players[1].body.vy = 0.0f;
        }
        snap_camera_to_local_player(gs);
    }

    if (accept_p1 && IsKeyPressed(KEY_F6)) {
        player_kill(&gs->players[0], &gs->projectiles, gs->audio, renderer, in);
    }

    player_update(&gs->players[0], in, &gs->level, &gs->projectiles, gs->audio, renderer, accept_p1, dt);

    if (gs->session_mode == SESSION_ONLINE_HOST) {
        /* Reconstruct real Client P2 InputState from streamed ENet mask */
        uint16_t cur_mask = net_session_get_remote_input_mask(gs->net);
        InputState p2_in;
        memset(&p2_in, 0, sizeof(p2_in));
        p2_in.gamepad_id = -1;
        p2_in.tick_mask     = cur_mask;
        p2_in.tick_pressed  = (uint16_t)(cur_mask & (uint16_t)(~gs->prev_remote_mask));
        p2_in.tick_released = (uint16_t)(gs->prev_remote_mask & (uint16_t)(~cur_mask));
        gs->prev_remote_mask = cur_mask;

        player_update(&gs->players[1], &p2_in, &gs->level, &gs->projectiles,
                      gs->audio, NULL, !gs->players[1].dead, dt);
    }

    projectile_pool_update(&gs->projectiles, &gs->level, dt);
    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);

    update_camera(gs, dt);

    bool goal_reached = (!gs->players[0].dead && gs->players[0].reached_goal) ||
                        (online && !gs->players[1].dead && gs->players[1].reached_goal) ||
                        (accept_p1 && IsKeyPressed(KEY_F5));

    if (goal_reached) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_LEVEL_CLEAR);
        }
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
        return;
    }

    bool all_dead = player_death_anim_done(&gs->players[0]) &&
                    (!online || player_death_anim_done(&gs->players[1]));

    if (all_dead) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_GAME_OVER);
        }
        renderer_reset_shake(renderer);
        input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_HOST) {
        host_broadcast_world_snap(gs, NET_SCREEN_PLAYING);
    }
}

static void render_playing_world(const GameState *gs) {
    level_render(&gs->level, gs->assets, gs->cam_pos, gs->stage_time_sec);
    enemy_pool_render(&gs->enemies, gs->assets, gs->cam_pos);

    if (game_state_is_online(gs)) {
        player_render(&gs->players[1], gs->assets, gs->cam_pos);
    }
    player_render(&gs->players[0], gs->assets, gs->cam_pos);
    projectile_pool_render(&gs->projectiles, gs->assets, gs->cam_pos);
}

static void update_level_clear(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    gs->screen_timer += dt;

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        check_client_host_launch(gs, renderer);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_HOST && (gs->world_tick % 10 == 0)) {
        host_broadcast_world_snap(gs, NET_SCREEN_LEVEL_CLEAR);
    }

    if (gs->screen_timer < 0.35f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
            if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                net_session_host_launch_credits(gs->net);
            }
            scene_credits_reset(&gs->credits);
            game_state_enter_screen(gs, SCREEN_CREDITS);
        } else {
            int next_id = gs->current_level + 1;
            if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                net_session_host_launch_game(gs->net, next_id);
            }
            game_state_start_campaign(gs, gs->session_mode, next_id);
        }
    }
}

static void render_level_clear(const GameState *gs, const InputState *in) {
    render_playing_world(gs);
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 6, 12, 24, 195 });

    int bw = 296, bh = 118;
    int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
    int by = (LUMPER_VIRTUAL_HEIGHT - bh) / 2;

    DrawRectangle(bx, by, bw, bh, (Color){ 12, 22, 38, 242 });
    DrawRectangleLines(bx, by, bw, bh, (Color){ 80, 255, 180, 255 });

    char hdr[64];
    snprintf(hdr, sizeof(hdr), "STAGE 0%d CLEARED!", gs->current_level);
    int hw = assets_measure_text(gs->assets, hdr, 18);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, by + 16, 18, (Color){ 80, 255, 180, 255 });

    int nw = assets_measure_text(gs->assets, gs->level.name, 10);
    assets_draw_text(gs->assets, gs->level.name, (LUMPER_VIRTUAL_WIDTH - nw) / 2, by + 46, 10, WHITE);

    char tbuf[48];
    snprintf(tbuf, sizeof(tbuf), "CLEAR TIME: %.1fs", gs->stage_time_sec);
    int tw = assets_measure_text(gs->assets, tbuf, 10);
    assets_draw_text(gs->assets, tbuf, (LUMPER_VIRTUAL_WIDTH - tw) / 2, by + 64, 10, GOLD);

    const char *next_msg = "Press Confirm for NEXT STAGE";
    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        next_msg = "Waiting for Host to launch next stage...";
    } else if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
        next_msg = (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX)
                       ? "Press [A] to view CREDITS"
                       : "Press Confirm to view CREDITS";
    } else if (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX) {
        next_msg = "Press [A] for NEXT STAGE";
    }

    int mw = assets_measure_text(gs->assets, next_msg, 10);
    assets_draw_text(gs->assets, next_msg, (LUMPER_VIRTUAL_WIDTH - mw) / 2, by + 90, 10, SKYBLUE);
}

static void update_game_over(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    gs->screen_timer += dt;

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        if (check_client_host_launch(gs, renderer)) {
            return;
        }
        if (gs->screen_timer >= 0.25f && input_is_pressed(in, INPUT_CANCEL)) {
            audio_play_sfx(gs->audio, SFX_UI_CANCEL);
            game_state_enter_screen(gs, SCREEN_START_MENU);
        }
        return;
    }

    if (input_is_pressed(in, INPUT_UP) || input_is_pressed(in, INPUT_DOWN)) {
        gs->gameover_selected = 1 - gs->gameover_selected;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (gs->screen_timer >= 0.25f) {
        if (input_is_pressed(in, INPUT_CANCEL)) {
            audio_play_sfx(gs->audio, SFX_UI_CANCEL);
            game_state_enter_screen(gs, SCREEN_START_MENU);
            return;
        }
        if (input_is_pressed(in, INPUT_CONFIRM)) {
            audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
            if (gs->gameover_selected == 0) {
                if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                    net_session_host_launch_game(gs->net, gs->current_level);
                }
                game_state_start_campaign(gs, gs->session_mode, gs->current_level);
            } else {
                game_state_enter_screen(gs, SCREEN_START_MENU);
            }
        }
    }
}

static void render_game_over(const GameState *gs, const InputState *in) {
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 16, 8, 12, 255 });

    const char *hdr = "MISSION FAILED";
    int hw = assets_measure_text(gs->assets, hdr, 22);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, 72, 22, (Color){ 245, 72, 88, 255 });

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        const char *wait = "Waiting for Host to retry stage...";
        int ww = assets_measure_text(gs->assets, wait, 10);
        assets_draw_text(gs->assets, wait, (LUMPER_VIRTUAL_WIDTH - ww) / 2, 138, 10, GOLD);

        const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                               ? "[Esc] Disconnect & Return to Title"
                               : "[B] Disconnect & Return to Title";
        int htw = assets_measure_text(gs->assets, hint, 9);
        assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, 212, 9, LIGHTGRAY);
        return;
    }

    const char *opts[2] = { "RETRY STAGE", "RETURN TO TITLE" };
    for (int i = 0; i < 2; ++i) {
        bool sel = (i == gs->gameover_selected);
        int oy = 128 + i * 24;
        int ow = 160;
        int ox = (LUMPER_VIRTUAL_WIDTH - ow) / 2;
        if (sel) {
            DrawRectangle(ox, oy - 4, ow, 20, (Color){ 78, 22, 32, 255 });
            DrawRectangleLines(ox, oy - 4, ow, 20, (Color){ 255, 110, 120, 255 });
            assets_draw_text(gs->assets, ">", ox + 8, oy + 1, 10, GOLD);
        }
        assets_draw_text(gs->assets, opts[i], ox + 22, oy + 1, 10, sel ? WHITE : GRAY);
    }

    const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                           ? "[Enter/Z] Confirm   [Esc] Title"
                           : "[A] Confirm   [B] Title";
    int htw = assets_measure_text(gs->assets, hint, 9);
    assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, 212, 9, LIGHTGRAY);
}

void game_state_update(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    switch (gs->screen) {
        case SCREEN_START_MENU:
            menu_start_update(gs, in, dt);
            break;
        case SCREEN_LOBBY:
            lobby_update(gs, in, dt);
            break;
        case SCREEN_PLAYING:
            update_playing(gs, in, renderer, dt);
            break;
        case SCREEN_LEVEL_CLEAR:
            update_level_clear(gs, in, renderer, dt);
            break;
        case SCREEN_GAME_OVER:
            update_game_over(gs, in, renderer, dt);
            break;
        case SCREEN_CREDITS:
            scene_credits_update(gs, in, dt);
            break;
        default:
            break;
    }
}

void game_state_render(const GameState *gs, const InputState *in, const Renderer *renderer) {
    switch (gs->screen) {
        case SCREEN_START_MENU:
            menu_start_render(gs, in);
            break;
        case SCREEN_LOBBY:
            lobby_render(gs, in);
            break;
        case SCREEN_PLAYING:
            render_playing_world(gs);
            hud_render(gs, in);
            if (gs->pause_menu_open) {
                menu_pause_render(gs, in, renderer);
            }
            break;
        case SCREEN_LEVEL_CLEAR:
            render_level_clear(gs, in);
            break;
        case SCREEN_GAME_OVER:
            render_game_over(gs, in);
            break;
        case SCREEN_CREDITS:
            scene_credits_render(gs, in);
            break;
        default:
            break;
    }
}
'@
$gameStateCode = $gameStateCode.Replace('/*__CLIENT_SHAKE_HOOK__*/', $clientShakeHook)
Write-Utf8File "src/core/game_state.c" $gameStateCode

# 11. src/core/app.c
Write-Utf8File "src/core/app.c" @'
#include "core/app.h"
#include "core/config.h"

#include <raylib.h>
#include <string.h>

bool app_init(App *app) {
    memset(app, 0, sizeof(*app));

    SetConfigFlags(FLAG_WINDOW_RESIZABLE | FLAG_VSYNC_HINT);
    InitWindow(LUMPER_WINDOW_WIDTH, LUMPER_WINDOW_HEIGHT, LUMPER_GAME_TITLE);
    if (!IsWindowReady()) {
        return false;
    }

    SetExitKey(KEY_NULL);
    SetTargetFPS(0);

    if (!renderer_init(&app->renderer, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT)) {
        CloseWindow();
        return false;
    }

    net_session_global_init();
    net_session_init(&app->net);

    assets_init(&app->assets);
    audio_init(&app->audio);
    shaders_init(&app->shaders);
    input_init(&app->input);
    game_state_init(&app->game, &app->assets, &app->audio, &app->shaders, &app->net);

    /* Phase 6C-1: Bind central Host broadcast hooks (no-ops unless Host + connected) */
    audio_set_net_broadcast(&app->audio, &app->net);
    shaders_set_net_broadcast(&app->shaders, &app->net, &app->game.cam_pos);

    app->running = true;
    return true;
}

void app_run(App *app) {
    while (app->running && !WindowShouldClose()) {
        float frame_dt = GetFrameTime();
        if (frame_dt > LUMPER_MAX_FRAME_DT) {
            frame_dt = LUMPER_MAX_FRAME_DT;
        }

        if (IsKeyPressed(KEY_F2)) {
            renderer_toggle_integer_scaling(&app->renderer);
        }
        if (IsKeyPressed(KEY_F11) || (IsKeyDown(KEY_LEFT_ALT) && IsKeyPressed(KEY_ENTER))) {
            ToggleBorderlessWindowed();
        }

        input_poll_hardware(&app->input);

        app->accumulator += (double)frame_dt;
        while (app->accumulator >= (double)LUMPER_FIXED_DT) {
            /* Poll ENet every tick regardless of Pause Menu or hit-stop */
            net_session_update(&app->net);

            input_step_tick(&app->input);
            game_state_update(&app->game, &app->input, &app->renderer, LUMPER_FIXED_DT);
            if (app->game.quit_requested) {
                app->running = false;
                break;
            }
            app->accumulator -= (double)LUMPER_FIXED_DT;
        }

        if (!app->running) {
            break;
        }

        if (app->game.screen != SCREEN_PLAYING) {
            renderer_reset_shake(&app->renderer);
        }

        shaders_update(&app->shaders, frame_dt);
        renderer_update(&app->renderer, frame_dt);
        renderer_begin_canvas(&app->renderer, (Color){ 10, 14, 24, 255 });
        game_state_render(&app->game, &app->input, &app->renderer);
        renderer_end_canvas(&app->renderer);
        renderer_present(&app->renderer, shaders_get_post_shader(&app->shaders));
    }
}

void app_shutdown(App *app) {
    net_session_disconnect(&app->net);
    net_session_global_shutdown();
    shaders_shutdown(&app->shaders);
    audio_shutdown(&app->audio);
    assets_shutdown(&app->assets);
    renderer_shutdown(&app->renderer);
    CloseWindow();
}
'@

Write-Host ""
Write-Host "Phase 6C-1 applied cleanly. Rebuild in CLion and run 2-window localhost test!" -ForegroundColor Cyan