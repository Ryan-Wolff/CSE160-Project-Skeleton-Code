/**
 * ANDES Lab - University of California, Merced
 * This class provides the basic functions of a network node.
 *
 * @author UCM ANDES Lab
 * @date   2013/09/03
 *
 */

#include <Timer.h>
#include "includes/CommandMsg.h"
#include "includes/packet.h"

configuration NodeC {}

implementation {
    components MainC;
    components Node;
    components new AMReceiverC(AM_PACK) as GeneralReceive;

    Node -> MainC.Boot;

    Node.Receive -> GeneralReceive;

    components ActiveMessageC;
    Node.AMControl -> ActiveMessageC;

    components new SimpleSendC(AM_PACK) as Sender;

    components CommandHandlerC;
    Node.CommandHandler -> CommandHandlerC;

    components NDiscoveryC;
    Node.NDiscovery -> NDiscoveryC;
    NDiscoveryC.Sender -> Sender;

    components LinkStateC;
    Node.LinkState -> LinkStateC;
    LinkStateC.NDiscovery -> NDiscoveryC;
    LinkStateC.Sender -> Sender;

    components IPC;
    Node.IP -> IPC;
    IPC.LinkState -> LinkStateC;
    IPC.Sender -> Sender;

    components TransportC;
    Node.Transport -> TransportC;
    TransportC.IP -> IPC;

    components StreamAppC;
    Node.StreamApp -> StreamAppC;
    StreamAppC.Transport -> TransportC;
}
