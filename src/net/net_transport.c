#include "net/net.h"
#include <enet/enet.h>

int lumper_net_transport_stub(void) {
    return (int)ENET_VERSION;
}
