/*
 * ANDES Lab - University of California, Merced
 * This class provides the basic functions of a network node.
 *
 * @author UCM ANDES Lab
 * @date   2013/09/03
 *
 */
#include <Timer.h>
#include "includes/command.h"
#include "includes/packet.h"
#include "includes/CommandMsg.h"
#include "includes/sendInfo.h"
#include "includes/channels.h"

module Node {
   uses interface Boot;

   uses interface SplitControl as AMControl;
   uses interface Receive;

   uses interface CommandHandler;

   uses interface NDiscovery;
   uses interface LinkState;
   uses interface IP;
   uses interface Transport;
   uses interface StreamApp;
}

implementation {
   event void Boot.booted() {
      call AMControl.start();
      dbg(GENERAL_CHANNEL, "Booted\n");
   }

   event void AMControl.startDone(error_t err) {
      if(err == SUCCESS) {
         dbg(GENERAL_CHANNEL, "Radio On\n");
         call NDiscovery.start();
         call LinkState.start();
      } else {
         // Retry until successful
         call AMControl.start();
      }
   }

   event void AMControl.stopDone(error_t err){}

   event void NDiscovery.neighborsChanged() {}

   event message_t* Receive.receive(message_t* msg, void* payload, uint8_t len) {
      dbg(GENERAL_CHANNEL, "Packet Received\n");
      if(len == sizeof(pack)) {
         pack* myMsg=(pack*) payload;

         if (call NDiscovery.isBeacon(myMsg)) {
            // "The beacons of Minas Tirith! The beacons are lit! Gondor [announces itself]!"
            // "And Rohan will [record it]. Muster the [neighbors list]"
            // dbg(NEIGHBOR_CHANNEL, "Packet (%d -> %d):\n\tseq: %d\n\tTTL: %d\n\tprotocol: %d\n\tpayload: %s\n", myMsg->src, myMsg->dest, myMsg->seq, myMsg->TTL, myMsg->protocol, myMsg->payload);
            call NDiscovery.receive(myMsg);
         } else if (myMsg->protocol == PROTOCOL_DV)
            call LinkState.receive(myMsg);
         else if (myMsg->protocol == PROTOCOL_TCP && myMsg->dest == TOS_NODE_ID)
            call Transport.receive(myMsg);
         else
            call IP.receive(myMsg);

         return msg;
      }

      dbg(GENERAL_CHANNEL, "Unknown Packet Type %d\n", len);
      return msg;
   }


   event void CommandHandler.ping(uint16_t destination, uint8_t *payload) {
      call IP.send(destination, payload);
   }

   event void CommandHandler.printNeighbors(){
      call NDiscovery.printNeighbors();
   }

   event void CommandHandler.printRouteTable() {
      call LinkState.printRoutes();
   }

   event void CommandHandler.printLinkState(){}

   event void CommandHandler.printDistanceVector() {
      call LinkState.printRoutes();
   }

   event void CommandHandler.setTestServer(uint16_t address, uint8_t port) {
      call Transport.testServer(address, port);
   }

   event void CommandHandler.setTestClient(uint16_t client, uint16_t server, uint8_t srcPort, uint8_t dstPort, uint16_t length, uint8_t mode) {
      call Transport.testClient(client, server, srcPort, dstPort, length, mode);
   }

   event void CommandHandler.testClose(uint16_t client, uint16_t server, uint8_t srcPort, uint8_t dstPort) {
      call Transport.testClose(client, server, srcPort, dstPort);
   }

   event void CommandHandler.testPause(uint16_t client, uint16_t server, uint8_t srcPort, uint8_t dstPort, bool pause) {
      call Transport.testPause(client, server, srcPort, dstPort, pause);
   }

   event void CommandHandler.testDrop(uint16_t source, uint16_t destination, uint8_t srcPort,
      uint8_t dstPort, uint8_t flags, bool matchSeq, uint16_t sequence,
      bool matchAck, uint16_t acknowledgment, uint8_t occurrence) {
      call IP.configureTransportDrop(source, destination, srcPort, dstPort, flags, matchSeq, sequence, matchAck, acknowledgment, occurrence);
   }

   event void CommandHandler.setAppServer(){}

   event void CommandHandler.setAppClient(){}

   // Configure StreamApp to listen on the command's target node and port.
   event void CommandHandler.streamServer(uint16_t nodeID, uint8_t listenPort) {
      call StreamApp.listenServer(nodeID, listenPort);
   }

   // Create a client stream from the command's source endpoint to its peer.
   event void CommandHandler.streamClient(uint16_t nodeID, uint8_t localPort, uint16_t peerNode, uint8_t peerPort, uint8_t messageTag) {
      call StreamApp.openClient(nodeID, localPort, peerNode, peerPort, messageTag);
   }
   
   // Begin producing data on the selected local stream socket.
   event void CommandHandler.streamStart(uint16_t nodeID, uint8_t localPort) {
      call StreamApp.start(nodeID, localPort);
   }
   
   // Pause or resume reads for the server-side socket identified by its peer.
   event void CommandHandler.streamPause(uint16_t serverNode, uint8_t serverPort, uint16_t clientNode, uint8_t clientPort, bool paused) {
      call StreamApp.pause(serverNode, serverPort, clientNode, clientPort, paused);
   }
   
   // Hold the selected client after its first message for close-isolation testing.
   event void CommandHandler.streamHold(uint16_t nodeID, uint8_t localPort) {
      call StreamApp.hold(nodeID, localPort);
   }
   
   // Resume a held client so it can send its short follow-up message.
   event void CommandHandler.streamContinue(uint16_t nodeID, uint8_t localPort) {
      call StreamApp.continueWithShortMessage(nodeID, localPort);
   }

   event void IP.pingReply(uint16_t source, uint8_t *payload) {
      dbg(GENERAL_CHANNEL, "Node %hu received ping reply from %hu: %s\n", TOS_NODE_ID, source, payload);
   }
}
