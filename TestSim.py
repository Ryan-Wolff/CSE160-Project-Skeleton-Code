#ANDES Lab - University of California, Merced
#Author: UCM ANDES Lab
#$Author: abeltran2 $
#$LastChangedDate: 2014-08-31 16:06:26 -0700 (Sun, 31 Aug 2014) $
#! /usr/bin/python
import sys
from TOSSIM import *
from CommandMsg import *

class TestSim:
    moteids=[]
    # COMMAND TYPES
    CMD_PING = 0
    CMD_NEIGHBOR_DUMP = 1
    CMD_ROUTE_DUMP=3
    CMD_TEST_CLIENT=4
    CMD_TEST_SERVER=5
    CMD_TEST_CLOSE=10
    CMD_TEST_PAUSE=11
    CMD_TEST_RESUME=12
    CMD_TEST_DROP=13
    CMD_STREAM_SERVER=14
    CMD_STREAM_CLIENT=15
    CMD_STREAM_START=16
    CMD_STREAM_PAUSE=17
    CMD_STREAM_RESUME=18
    CMD_STREAM_HOLD=19
    CMD_STREAM_CONTINUE=20

    # CHANNELS - see includes/channels.h
    COMMAND_CHANNEL="command";
    GENERAL_CHANNEL="general";

    # Project 1
    NEIGHBOR_CHANNEL="neighbor";
    FLOODING_CHANNEL="flooding";

    # Project 2
    ROUTING_CHANNEL="routing";

    # Project 3
    TRANSPORT_CHANNEL="transport";

    # Project 4
    PROJECT4_SOCKET_CHANNEL="project4-socket";
    PROJECT4_APP_CHANNEL="project4-app";

    # Personal Debuggin Channels for some of the additional models implemented.
    HASHMAP_CHANNEL="hashmap";

    # Initialize Vars
    numMote=0

    def __init__(self):
        self.t = Tossim([])
        self.t.randomSeed(1)
        self.r = self.t.radio()

        #Create a Command Packet
        self.msg = CommandMsg()
        self.pkt = self.t.newPacket()
        self.pkt.setType(self.msg.get_amType())

    # Load a topo file and use it.
    def loadTopo(self, topoFile):
        print 'Creating Topo!'
        # Read topology file.
        topoFile = 'topo/'+topoFile
        f = open(topoFile, "r")
        self.numMote = int(f.readline());
        print 'Number of Motes', self.numMote
        for line in f:
            s = line.split()
            if s:
                print " ", s[0], " ", s[1], " ", s[2];
                self.r.add(int(s[0]), int(s[1]), float(s[2]))
                if not int(s[0]) in self.moteids:
                    self.moteids=self.moteids+[int(s[0])]
                if not int(s[1]) in self.moteids:
                    self.moteids=self.moteids+[int(s[1])]

    # Load a noise file and apply it.
    def loadNoise(self, noiseFile):
        if self.numMote == 0:
            print "Create a topo first"
            return;

        # Get and Create a Noise Model
        noiseFile = 'noise/'+noiseFile;
        noise = open(noiseFile, "r")
        for line in noise:
            str1 = line.strip()
            if str1:
                val = int(str1)
            for i in self.moteids:
                self.t.getNode(i).addNoiseTraceReading(val)

        for i in self.moteids:
            print "Creating noise model for ",i;
            self.t.getNode(i).createNoiseModel()

    def bootNode(self, nodeID):
        if self.numMote == 0:
            print "Create a topo first"
            return;
        self.t.getNode(nodeID).bootAtTime(1333*nodeID);

    def bootAll(self):
        i=0;
        for i in self.moteids:
            self.bootNode(i);

    def moteOff(self, nodeID):
        self.t.getNode(nodeID).turnOff();

    def moteOn(self, nodeID):
        self.t.getNode(nodeID).turnOn();

    def run(self, ticks):
        for i in range(ticks):
            self.t.runNextEvent()

    # Rough run time. tickPerSecond does not work.
    def runTime(self, amount):
        self.run(amount*1000)

    def runForSeconds(self, seconds):
        target = self.t.time() + seconds * self.t.ticksPerSecond()
        while self.t.time() < target:
            self.t.runNextEvent()

    # Generic Command
    def sendCMD(self, ID, dest, payloadStr):
        # Each scheduled command needs its own packet object. Reusing self.pkt
        # lets later same-tick commands overwrite the earlier command payload.
        msg = CommandMsg()
        pkt = self.t.newPacket()
        pkt.setType(msg.get_amType())
        msg.set_dest(dest)
        msg.set_id(ID)
        msg.setString_payload(payloadStr)
        pkt.setData(msg.data)
        pkt.setDestination(dest)
        pkt.deliver(dest, self.t.time() + 5)

    def ping(self, source, dest, msg):
        self.sendCMD(self.CMD_PING, source, "{0}{1}".format(chr(dest),msg));

    def neighborDMP(self, destination):
        self.sendCMD(self.CMD_NEIGHBOR_DUMP, destination, "neighbor command");

    def routeDMP(self, destination):
        self.sendCMD(self.CMD_ROUTE_DUMP, destination, "routing command");

    def sendRawCMD(self, commandID, targetNode, payloadBytes):
        """Send a command with an explicit byte payload to one simulator node."""
        msg = CommandMsg()
        pkt = self.t.newPacket()
        pkt.setType(msg.get_amType())
        msg.set_dest(targetNode)
        msg.set_id(commandID)
        for payloadIndex in range(25):
            msg.setElement_payload(payloadIndex, 0)
        for payloadIndex in range(len(payloadBytes)):
            msg.setElement_payload(payloadIndex, payloadBytes[payloadIndex] & 0xff)
        pkt.setData(msg.data)
        pkt.setDestination(targetNode)
        pkt.deliver(targetNode, self.t.time() + 5)

    def cmdTestServer(self, serverAddress, listenPort):
        self.sendRawCMD(self.CMD_TEST_SERVER, serverAddress,
                        [(serverAddress >> 8), serverAddress & 255, listenPort])

    def cmdTestClient(self, clientAddress, serverAddress, srcPort, destPort, transferBytes, stopWait=False, flowControl=False):
        mode = 2 if flowControl else (1 if stopWait else 0)
        self.sendRawCMD(self.CMD_TEST_CLIENT, clientAddress,
                        [(clientAddress >> 8), clientAddress & 255,
                         (serverAddress >> 8), serverAddress & 255, srcPort, destPort,
                         (transferBytes >> 8), transferBytes & 255, mode])

    def cmdClientClose(self, clientAddress, serverAddress, srcPort, destPort):
        self.sendRawCMD(self.CMD_TEST_CLOSE, clientAddress,
                        [(clientAddress >> 8), clientAddress & 255,
                         (serverAddress >> 8), serverAddress & 255, srcPort, destPort])

    def cmdTestPause(self, serverAddress, clientAddress, srcPort, destPort):
        self.sendRawCMD(self.CMD_TEST_PAUSE, serverAddress,
                        [(clientAddress >> 8), clientAddress & 255,
                         (serverAddress >> 8), serverAddress & 255, srcPort, destPort])

    def cmdTestResume(self, serverAddress, clientAddress, srcPort, destPort):
        self.sendRawCMD(self.CMD_TEST_RESUME, serverAddress,
                        [(clientAddress >> 8), clientAddress & 255,
                         (serverAddress >> 8), serverAddress & 255, srcPort, destPort])

    def cmdStreamServer(self, nodeID, listenPort):
        """Ask nodeID to listen for stream connections on listenPort."""
        self.sendRawCMD(self.CMD_STREAM_SERVER, nodeID, [(nodeID >> 8), nodeID & 255, listenPort])

    def cmdStreamClient(self, clientNode, localPort, serverNode, serverPort, connectionTag):
        """Create a tagged client socket from clientNode to a server endpoint."""
        if isinstance(connectionTag, str):
            connectionTag = ord(connectionTag)
        self.sendRawCMD(self.CMD_STREAM_CLIENT, clientNode, [(clientNode >> 8), clientNode & 255,
                        (serverNode >> 8), serverNode & 255, localPort, serverPort, connectionTag])

    def cmdStreamStart(self, nodeID, localPort):
        """Start the stream producer bound to localPort on nodeID."""
        self.sendRawCMD(self.CMD_STREAM_START, nodeID, [(nodeID >> 8), nodeID & 255, localPort])

    def cmdStreamPause(self, serverNode, serverPort, clientNode, clientPort):
        """Pause reads on the server-side stream matching the client endpoint."""
        self.sendRawCMD(self.CMD_STREAM_PAUSE, serverNode, [(serverNode >> 8), serverNode & 255,
                        (clientNode >> 8), clientNode & 255, serverPort, clientPort])

    def cmdStreamResume(self, serverNode, serverPort, clientNode, clientPort):
        """Resume reads on the server-side stream matching the client endpoint."""
        self.sendRawCMD(self.CMD_STREAM_RESUME, serverNode, [(serverNode >> 8), serverNode & 255,
                        (clientNode >> 8), clientNode & 255, serverPort, clientPort])

    def cmdStreamHold(self, nodeID, localPort):
        """Hold the designated client after its first echoed message."""
        self.sendRawCMD(self.CMD_STREAM_HOLD, nodeID, [(nodeID >> 8), nodeID & 255, localPort])

    def cmdStreamContinue(self, nodeID, localPort):
        """Allow the held client to send its short follow-up message."""
        self.sendRawCMD(self.CMD_STREAM_CONTINUE, nodeID, [(nodeID >> 8), nodeID & 255, localPort])

    def cmdTestDrop(self, intermediate, source, destination, srcPort, dstPort,
                    flags, sequence=None, acknowledgment=None, occurrence=1):
        values = [(source >> 8), source & 255, (destination >> 8), destination & 255,
                  srcPort, dstPort, flags, 1 if sequence is not None else 0,
                  ((sequence or 0) >> 8), (sequence or 0) & 255,
                  1 if acknowledgment is not None else 0,
                  ((acknowledgment or 0) >> 8), (acknowledgment or 0) & 255,
                  occurrence]
        self.sendRawCMD(self.CMD_TEST_DROP, intermediate, values)

    def addChannel(self, channelName, out=sys.stdout):
        print 'Adding Channel', channelName;
        self.t.addChannel(channelName, out);

def main():
    s = TestSim();
    s.runTime(10);
    s.loadTopo("long_line.topo");
    s.loadNoise("no_noise.txt");
    s.bootAll();
    s.addChannel(s.COMMAND_CHANNEL);
    s.addChannel(s.GENERAL_CHANNEL);

    s.runTime(20);
    s.ping(1, 2, "Hello, World");
    s.runTime(10);
    s.ping(1, 3, "Hi!");
    s.runTime(20);

if __name__ == '__main__':
    main()
