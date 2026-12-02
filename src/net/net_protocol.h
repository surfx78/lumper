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