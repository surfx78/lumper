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
#define NET_WFLAG_CHECKPOINT    (1u << 2)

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
    NET_FX_SFX,
    NET_FX_TILE_BREAK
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
void net_session_emit_tile_break(NetSession *s, uint8_t tx, uint8_t ty);
bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev);

#endif /* LUMPER_NET_H */