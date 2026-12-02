#include "net/net.h"
#include "net/net_protocol.h"

#include <enet/enet.h>
#include <stdlib.h>
#include <string.h>

struct NetTransport {
    ENetHost *host;
    ENetPeer *peer;
    bool is_host;
};

static bool s_enet_initialized = false;

bool net_transport_global_init(void) {
    if (s_enet_initialized) {
        return true;
    }
    if (enet_initialize() != 0) {
        return false;
    }
    s_enet_initialized = true;
    return true;
}

void net_transport_global_shutdown(void) {
    if (s_enet_initialized) {
        enet_deinitialize();
        s_enet_initialized = false;
    }
}

NetTransport *net_transport_create_host(uint16_t port) {
    if (!s_enet_initialized && !net_transport_global_init()) {
        return NULL;
    }

    ENetAddress addr;
    addr.host = ENET_HOST_ANY;
    addr.port = port;

    /* Max 1 remote peer (2-player Co-op: Host + 1 Client) */
    ENetHost *host = enet_host_create(&addr, 1, NET_CH_COUNT, 0, 0);
    if (!host) {
        return NULL;
    }

    NetTransport *t = (NetTransport *)calloc(1, sizeof(*t));
    if (!t) {
        enet_host_destroy(host);
        return NULL;
    }

    t->host = host;
    t->peer = NULL;
    t->is_host = true;
    return t;
}

NetTransport *net_transport_create_client(const char *ip, uint16_t port) {
    if (!ip || !*ip) {
        return NULL;
    }
    if (!s_enet_initialized && !net_transport_global_init()) {
        return NULL;
    }

    ENetHost *host = enet_host_create(NULL, 1, NET_CH_COUNT, 0, 0);
    if (!host) {
        return NULL;
    }

    ENetAddress addr;
    if (enet_address_set_host(&addr, ip) != 0) {
        enet_host_destroy(host);
        return NULL;
    }
    addr.port = port;

    ENetPeer *peer = enet_host_connect(host, &addr, NET_CH_COUNT, 0);
    if (!peer) {
        enet_host_destroy(host);
        return NULL;
    }

    NetTransport *t = (NetTransport *)calloc(1, sizeof(*t));
    if (!t) {
        enet_peer_reset(peer);
        enet_host_destroy(host);
        return NULL;
    }

    t->host = host;
    t->peer = peer;
    t->is_host = false;
    return t;
}

void net_transport_destroy(NetTransport *t) {
    if (!t) return;

    if (t->peer && t->host) {
        enet_peer_disconnect_now(t->peer, 0);
        enet_host_flush(t->host);
        t->peer = NULL;
    }
    if (t->host) {
        enet_host_destroy(t->host);
        t->host = NULL;
    }
    free(t);
}

bool net_transport_poll(NetTransport *t, NetTransportEvent *out_ev) {
    if (!t || !t->host || !out_ev) {
        return false;
    }

    ENetEvent ev;
    int res = enet_host_service(t->host, &ev, 0);
    if (res <= 0) {
        return false;
    }

    out_ev->type = NET_EV_NONE;
    out_ev->channel = 0;
    out_ev->data_len = 0;

    switch (ev.type) {
        case ENET_EVENT_TYPE_CONNECT:
            if (t->is_host) {
                if (t->peer != NULL && t->peer != ev.peer) {
                    /* Room is full (2P max) */
                    enet_peer_disconnect_now(ev.peer, 0);
                    return false;
                }
                t->peer = ev.peer;
            }
            /* Tight timeout (6s) so disconnects show promptly without false positives */
            enet_peer_timeout(ev.peer, 0, 3000, 6000);
            out_ev->type = NET_EV_CONNECT;
            return true;

        case ENET_EVENT_TYPE_RECEIVE:
            out_ev->type = NET_EV_PACKET;
            out_ev->channel = ev.channelID;
            if (ev.packet && ev.packet->data) {
                size_t copy_len = ev.packet->dataLength;
                if (copy_len > sizeof(out_ev->data)) {
                    copy_len = sizeof(out_ev->data);
                }
                memcpy(out_ev->data, ev.packet->data, copy_len);
                out_ev->data_len = copy_len;
            }
            if (ev.packet) {
                enet_packet_destroy(ev.packet);
            }
            return true;

        case ENET_EVENT_TYPE_DISCONNECT:
            if (t->peer == ev.peer) {
                t->peer = NULL;
            }
            out_ev->type = NET_EV_DISCONNECT;
            return true;

        case ENET_EVENT_TYPE_NONE:
        default:
            return false;
    }
}

bool net_transport_send(NetTransport *t, uint8_t channel, const void *data, size_t len, bool reliable) {
    if (!t || !t->host || !t->peer || !data || len == 0) {
        return false;
    }
    if (t->peer->state != ENET_PEER_STATE_CONNECTED) {
        return false;
    }

    enet_uint32 flags = reliable ? ENET_PACKET_FLAG_RELIABLE : 0u;
    ENetPacket *pkt = enet_packet_create(data, len, flags);
    if (!pkt) {
        return false;
    }

    if (enet_peer_send(t->peer, channel, pkt) != 0) {
        enet_packet_destroy(pkt);
        return false;
    }
    return true;
}

void net_transport_flush(NetTransport *t) {
    if (t && t->host) {
        enet_host_flush(t->host);
    }
}

uint32_t net_transport_get_rtt_ms(const NetTransport *t) {
    if (!t || !t->peer || t->peer->state != ENET_PEER_STATE_CONNECTED) {
        return 0u;
    }
    return (uint32_t)t->peer->roundTripTime;
}