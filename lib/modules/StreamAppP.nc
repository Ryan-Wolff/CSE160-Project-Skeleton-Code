#include <Timer.h>
#include "../../includes/socket.h"
#include "../../includes/channels.h"

module StreamAppP {
    provides interface StreamApp;
    uses interface Transport;
    uses interface Timer<TMilli> as AppTimer;
}

implementation {
    enum {
        APP_CONNECTION_CAPACITY = 6,
        MESSAGE_LENGTH = 256,
        CLIENT_WRITE_CHUNK = 31,
        SERVER_ECHO_CHUNK = 32
    };

    typedef struct app_connection {
        bool isActive, isClient, hasStarted, isClosing, hasFailed, holdAfterFirstMessage, hasStartedSecondMessage, hasCompletedSecondMessage, hasReportedEof, isEstablished, hasReportedWouldBlock, hasReportedWriteWouldBlock, hasLoggedAppPause;
        socket_t socketDescriptor;
        uint16_t localNode, remoteNode;
        uint8_t localPort, remotePort, messageTag;
        uint16_t bytesSent, bytesReceived, serverBytesRead, serverEchoBytesAccepted;
        uint8_t secondMessageBytesSent, secondMessageBytesReceived;
        uint8_t pendingEchoBuffer[SERVER_ECHO_CHUNK];
        uint8_t pendingLength, pendingOffset;
        uint16_t messageByteCount;
    } app_connection_t;

    app_connection_t appConnections[APP_CONNECTION_CAPACITY];
    socket_t listenerDescriptor = 255;
    uint8_t listenerPort = 0;
    uint16_t pausedClientNode = 0;
    uint8_t pausedClientPort = 0;
    bool isPauseArmed = FALSE;

    // Generate the exact expected byte using offset
    uint8_t expectedMessageByte(uint8_t messageTag, uint16_t offset) {
        switch(offset) {
            case 0:
                return 'P';
            case 1:
                return '4';
            case 2:
                return '[';
            case 3:
                return messageTag;
            case 4:
                return ']';
            case 5:
                return ':';
            case 6:
                return ' ';
        }

        if (offset == MESSAGE_LENGTH - 1)
            return 10;

        return (uint8_t)('!' + ((offset * 17 + messageTag) % 90));
    }

    // Scans app table for an inactive record
    // returns the slot index, or -1 when all six are occupied.
    int8_t findFreeAppSlot(void) {
        uint8_t index;
        for (index = 0; index < APP_CONNECTION_CAPACITY; index++) {
            if (!appConnections[index].isActive)
                return index;
        }
        return -1;
    }

    void ensureAppTimer(void) {
        if (!call AppTimer.isRunning())
            call AppTimer.startPeriodic(500);
    }

    uint32_t appTimeNow(void) {
        return call AppTimer.getNow();
    }

    command error_t StreamApp.listenServer(uint16_t node, uint8_t port) {
        socket_addr_t localAddress;
        socket_t bindProbeDescriptor, duplicateBindDescriptor, testDescriptors[6];
        uint8_t allocatedDescriptorCount = 0, index;
        uint8_t testByte = 0;
        int16_t apiResult;

        if (node != TOS_NODE_ID || port == 0 || listenerDescriptor != 255)
            return FAIL;

        apiResult = call Transport.read(255, &testByte, 1);
        dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu API invalid-fd read=%hd expected=%d\n", TOS_NODE_ID, apiResult, SOCKET_INVALID);

        bindProbeDescriptor = call Transport.socket();
        duplicateBindDescriptor = call Transport.socket();

        if (bindProbeDescriptor != 255 && duplicateBindDescriptor != 255) {
            localAddress.addr = node;
            localAddress.port = port;
            call Transport.bind(bindProbeDescriptor, &localAddress);
            apiResult = call Transport.bind(duplicateBindDescriptor, &localAddress);
            dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu API occupied-bind=%hd expected=%d\n", TOS_NODE_ID, apiResult, SOCKET_ADDR_IN_USE);
            call Transport.release(bindProbeDescriptor);
            call Transport.release(duplicateBindDescriptor);
        }

        listenerDescriptor = call Transport.socket();
        if (listenerDescriptor == 255)
            return FAIL;

        localAddress.addr = node;
        localAddress.port = port;

        if (call Transport.bind(listenerDescriptor, &localAddress) != SUCCESS || call Transport.listen(listenerDescriptor) != SUCCESS) {
            call Transport.closeListener(listenerDescriptor);
            listenerDescriptor = 255;
            return FAIL;
        }

        call Transport.setStreamMode(listenerDescriptor);
        listenerPort = port;
        ensureAppTimer();
        dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu LISTEN local=%hu:%hhu backlog=2\n", TOS_NODE_ID, listenerDescriptor, node, port);

        apiResult = call Transport.accept(listenerDescriptor);
        dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu API accept-empty=%hd expected=%d\n", TOS_NODE_ID, listenerDescriptor, apiResult, SOCKET_WOULD_BLOCK);

        for (; allocatedDescriptorCount < 6 && (testDescriptors[allocatedDescriptorCount] = call Transport.socket()) != 255; allocatedDescriptorCount++) {}

        apiResult = call Transport.socket();
        dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu API descriptor-exhaustion=%hd expected=255\n", TOS_NODE_ID, apiResult);

        for (index = 0; index < allocatedDescriptorCount; index++)
            call Transport.release(testDescriptors[index]);

        return SUCCESS;
    }

    // Create an independent client socket and begin its asynchronous handshake
    command error_t StreamApp.openClient(uint16_t node, uint8_t localPort, uint16_t remoteNode, uint8_t remotePort, uint8_t messageTag) {
        int8_t appSlot;
        socket_t socketDescriptor;
        socket_addr_t localAddress, remoteAddress;

        if (node != TOS_NODE_ID || remoteNode == 0 || remoteNode >= ROOT_SOCKET_ADDR
            || remotePort == 0 || remotePort == ROOT_SOCKET_PORT || localPort == 0
            || localPort == ROOT_SOCKET_PORT || messageTag < 33 || messageTag > 126)
            return FAIL;

        appSlot = findFreeAppSlot();

        if (appSlot < 0)
            return FAIL;

        socketDescriptor = call Transport.socket();
        if (socketDescriptor == 255)
            return FAIL;

        // Binds local endpoint before starting the remote handshake
        localAddress.addr = node;
        localAddress.port = localPort;
        remoteAddress.addr = remoteNode;
        remoteAddress.port = remotePort;

        if (call Transport.bind(socketDescriptor, &localAddress) != SUCCESS) {
            // If setup fails, release all resources
            call Transport.release(socketDescriptor);
            return FAIL;
        }

        // Prepare transport settings and save app state
        call Transport.setStreamMode(socketDescriptor);
        memset(&appConnections[appSlot], 0, sizeof(app_connection_t));

        appConnections[appSlot].isActive = TRUE;
        appConnections[appSlot].isClient = TRUE;
        appConnections[appSlot].socketDescriptor = socketDescriptor;
        appConnections[appSlot].localNode = node;
        appConnections[appSlot].remoteNode = remoteNode;
        appConnections[appSlot].localPort = localPort;
        appConnections[appSlot].remotePort = remotePort;
        appConnections[appSlot].messageTag = messageTag;

        // Start an asynchronous handshake with connect, and then the timer will deal w/ it after return
        if (call Transport.connect(socketDescriptor, &remoteAddress) != SUCCESS) {
            // If setup fails, release all resources
            memset(&appConnections[appSlot], 0, sizeof(app_connection_t));
            call Transport.release(socketDescriptor);
            return FAIL;
        }

        ensureAppTimer();
        dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu CONNECTING local=%hu:%hhu remote=%hu:%hhu tag=%c\n", TOS_NODE_ID, socketDescriptor, node, localPort, remoteNode, remotePort, messageTag);
        return SUCCESS;
    }

    // Allow the prepared client on this local port to begin producing its message
    command error_t StreamApp.start(uint16_t node, uint8_t localPort) {
        uint8_t index;
        if (node != TOS_NODE_ID)
            return FAIL;

        for (index = 0; index < APP_CONNECTION_CAPACITY; index++) {
            if (appConnections[index].isActive && appConnections[index].isClient && appConnections[index].localPort == localPort) {
                appConnections[index].hasStarted = TRUE;
                return SUCCESS;
            }
        }
        return FAIL;
    }

    // Marks client to stay open after its first echo validates
    command error_t StreamApp.hold(uint16_t node, uint8_t localPort) {
        uint8_t index;

        if (node != TOS_NODE_ID)
            return FAIL;

        for (index = 0; index < APP_CONNECTION_CAPACITY; index++) {
            if (appConnections[index].isActive && appConnections[index].isClient && appConnections[index].localPort == localPort) {
                appConnections[index].holdAfterFirstMessage = TRUE;
                return SUCCESS;
            }
        }

        return FAIL;
    }

    // Start the follow-up message on a held, already-validated client (only after client has received all 256 bytes)
    command error_t StreamApp.continueWithShortMessage(uint16_t node, uint8_t localPort) {
        uint8_t index;

        if (node != TOS_NODE_ID)
            return FAIL;

        for (index = 0; index < APP_CONNECTION_CAPACITY; index++) {
            if (appConnections[index].isActive && appConnections[index].isClient && appConnections[index].localPort == localPort && appConnections[index].bytesReceived == MESSAGE_LENGTH) {
                appConnections[index].hasStartedSecondMessage = TRUE;
                return SUCCESS;
            }
        }

        return FAIL;
    }

    // Blocks Transport.read()
    // the transport still runs, sends acknowledgments, and advertises the shrinking receive window
    command error_t StreamApp.pause(uint16_t serverNode, uint8_t serverPort, uint16_t clientNode, uint8_t clientPort, bool paused) {
        uint8_t index;

        if (serverNode != TOS_NODE_ID || serverPort != listenerPort || clientNode == 0 || clientPort == 0)
            return FAIL;
        
        pausedClientNode = clientNode;
        pausedClientPort = clientPort;
        isPauseArmed = paused;
        dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu STREAM_%s local=%hu:%hhu peer=%hu:%hhu\n", TOS_NODE_ID, paused ? "PAUSE":"RESUME", serverNode, serverPort, clientNode, clientPort);
        
        if (!paused)
            return SUCCESS;
        for (index = 0; index < APP_CONNECTION_CAPACITY; index++) {
            if (appConnections[index].isActive && !appConnections[index].isClient && appConnections[index].remoteNode == clientNode && appConnections[index].remotePort == clientPort)
                return SUCCESS;
        }
        return SUCCESS;
    }

    // Accept every currently ready connection until app table is full
    void acceptReadyConnections(void) {
        uint8_t attempts;

        if (listenerDescriptor == 255)
            return;

        for (attempts = 0; attempts < APP_CONNECTION_CAPACITY; attempts++) {
            int16_t accepted = call Transport.accept(listenerDescriptor);
            socket_t socketDescriptor;
            int8_t appSlot;

            if (accepted == SOCKET_WOULD_BLOCK)
                return;

            if (accepted < 0)
                return;

            socketDescriptor = (socket_t)accepted;
            appSlot = findFreeAppSlot();

            if (appSlot < 0) {
                dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu ACCEPT_NO_APP_SLOT fd=%hhu\n", TOS_NODE_ID, socketDescriptor);
                return;
            }

            memset(&appConnections[appSlot], 0, sizeof(app_connection_t));
            appConnections[appSlot].isActive = TRUE;
            appConnections[appSlot].socketDescriptor = socketDescriptor;
            appConnections[appSlot].localNode = TOS_NODE_ID;
            appConnections[appSlot].localPort = listenerPort;

            // Keep both peer fields, since ports alone aren't enough for identity
            call Transport.peer(socketDescriptor, &appConnections[appSlot].remoteNode, &appConnections[appSlot].remotePort);
            dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu ACCEPT local=%hu:%hhu remote=%hu:%hhu\n", TOS_NODE_ID, socketDescriptor, appConnections[appSlot].localNode, appConnections[appSlot].localPort, appConnections[appSlot].remoteNode, appConnections[appSlot].remotePort);
        }
    }

    // Advance one client handshake, partial write, echo check, and graceful close
    void serviceClientConnection(app_connection_t *connection) {
        uint8_t bytes[CLIENT_WRITE_CHUNK], echoReadBuffer[19], index;
        int16_t ioResult;
        uint8_t readCapacity;

        if (call Transport.status(connection->socketDescriptor) >= SOCKET_STATUS_FAILED) {
            uint8_t finalStatus = call Transport.status(connection->socketDescriptor);

            if (finalStatus == SOCKET_STATUS_FAILED)
                connection->hasFailed = TRUE;

            if (connection->isClosing && finalStatus == SOCKET_STATUS_INVALID && !connection->hasFailed)
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_OK bytes=%hu close=complete\n", TOS_NODE_ID, connection->socketDescriptor, connection->holdAfterFirstMessage ? (MESSAGE_LENGTH + 4) : MESSAGE_LENGTH);
            else
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_FAIL bytes=%hu close-status=%hhu\n", TOS_NODE_ID, connection->socketDescriptor, connection->bytesReceived, finalStatus);
            memset(connection, 0, sizeof(app_connection_t));
            return;
        }

        // Do not send or read application data until the handshake has opened the socket
        if (call Transport.status(connection->socketDescriptor) != SOCKET_STATUS_OPEN)
            return;

        if (!connection->isEstablished) {
            connection->isEstablished = TRUE;
            dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu ESTABLISHED local=%hu:%hhu remote=%hu:%hhu\n", TOS_NODE_ID, connection->socketDescriptor, connection->localNode, connection->localPort, connection->remoteNode, connection->remotePort);
        }
        
        if (connection->hasStarted && connection->bytesSent < MESSAGE_LENGTH) {
            // Build the next bounded slice from the saved stream offset
            uint16_t offer = MESSAGE_LENGTH - connection->bytesSent;
            if (offer > CLIENT_WRITE_CHUNK)
                offer = CLIENT_WRITE_CHUNK;

            for (index = 0; index < offer; index++)
                bytes[index] = expectedMessageByte(connection->messageTag, connection->bytesSent + index);

            ioResult = call Transport.write(connection->socketDescriptor, bytes, offer);

            if (ioResult  >0) {
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu WRITE requested=%hu accepted=%hd total=%hu/%u\n", TOS_NODE_ID, connection->socketDescriptor, offer, ioResult, connection->bytesSent + ioResult, MESSAGE_LENGTH);
                // Transport may accept only a prefix, retry the remaining suffix next tick
                connection->bytesSent += ioResult;
            } else if (ioResult == SOCKET_WOULD_BLOCK && !connection->hasReportedWriteWouldBlock) {
                connection->hasReportedWriteWouldBlock = TRUE;
                dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu WRITE would-block retry-suffix=%hu\n", TOS_NODE_ID, connection->socketDescriptor, connection->bytesSent);
            }
        }

        // Vary read sizes so validation exercises messages split across many reads
        readCapacity = (connection->messageTag & 1) ? 7 : 19;
        ioResult = (connection->bytesReceived < MESSAGE_LENGTH) ? call Transport.read(connection->socketDescriptor, echoReadBuffer, readCapacity) : SOCKET_WOULD_BLOCK;

        if (ioResult > 0) {
            // Compare each returned byte at its offset, then advance by bytes red
            for (index = 0; index < ioResult; index++) {
                uint8_t expectedByte = expectedMessageByte(connection->messageTag, connection->bytesReceived);
                if (echoReadBuffer[index] != expectedByte) {
                    connection->hasFailed = TRUE;
                    dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_MISMATCH offset=%hu got=%hhu expected=%hhu\n", TOS_NODE_ID, connection->socketDescriptor, connection->bytesReceived, echoReadBuffer[index], expectedByte);
                }
                if (echoReadBuffer[index] == 10 && connection->bytesReceived != MESSAGE_LENGTH - 1)
                    connection->hasFailed = TRUE;
                connection->bytesReceived++;
            }
            dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_READ capacity=%hhu count=%hd total=%hu\n", TOS_NODE_ID, connection->socketDescriptor, readCapacity, ioResult, connection->bytesReceived);
        } else if (ioResult == SOCKET_WOULD_BLOCK && !connection->hasReportedWouldBlock) {
            connection->hasReportedWouldBlock = TRUE;
            dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu OPEN_READ would-block\n", TOS_NODE_ID, connection->socketDescriptor);
        } else if (ioResult == SOCKET_EOF && connection->bytesReceived < MESSAGE_LENGTH) {
            // End of file hit b4 the full echo is validated, so peer must have closed early
            connection->hasFailed = TRUE;
            dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu EARLY_EOF offset=%hu\n", TOS_NODE_ID, connection->socketDescriptor, connection->bytesReceived);
        }

        if (connection->bytesSent == MESSAGE_LENGTH && connection->bytesReceived == MESSAGE_LENGTH && connection->holdAfterFirstMessage && connection->hasStartedSecondMessage && !connection->hasCompletedSecondMessage) {
            // The held connection sends and validates its follow up
            uint8_t secondMessageBuffer[4];
            const uint8_t secondMessageExpected[4] = {'R', connection->messageTag, '!', '\n'};

            for (index = 0; index < 4 - connection->secondMessageBytesSent; index++)
                secondMessageBuffer[index] = secondMessageExpected[connection->secondMessageBytesSent + index];

            if (connection->secondMessageBytesSent < 4) {
                ioResult = call Transport.write(connection->socketDescriptor, secondMessageBuffer, 4 - connection->secondMessageBytesSent);
                if (ioResult > 0)
                    connection->secondMessageBytesSent += ioResult;
            }

            ioResult = call Transport.read(connection->socketDescriptor, echoReadBuffer, readCapacity);
            if (ioResult > 0) {
                for (index = 0; index < ioResult; index++) {
                    if (connection->secondMessageBytesReceived >= 4 || echoReadBuffer[index] != secondMessageExpected[connection->secondMessageBytesReceived])
                        connection->hasFailed = TRUE;
                    else
                        connection->secondMessageBytesReceived++;
                }
            }

            if (connection->secondMessageBytesReceived == 4 && !connection->hasCompletedSecondMessage) {
                connection->hasCompletedSecondMessage = TRUE;
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu SECOND_MESSAGE_OK bytes=4\n", TOS_NODE_ID, connection->socketDescriptor);
            }
        }

        if (connection->bytesSent == MESSAGE_LENGTH && connection->bytesReceived == MESSAGE_LENGTH && !connection->holdAfterFirstMessage && !connection->isClosing) {
            // Request graceful close only after the complete echo round trip is done and checked
            int8_t closeResult = call Transport.close(connection->socketDescriptor);

            if (closeResult == SUCCESS || call Transport.status(connection->socketDescriptor) == SOCKET_STATUS_FIN_WAIT
                || call Transport.status(connection->socketDescriptor) == SOCKET_STATUS_TIME_WAIT) {
                connection->isClosing = TRUE;
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_VALIDATED bytes=256 close=requested\n", TOS_NODE_ID, connection->socketDescriptor);
            } else
                dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu CLOSE_RETRY result=%d\n", TOS_NODE_ID, connection->socketDescriptor, closeResult);
        }

        if (connection->hasCompletedSecondMessage && !connection->isClosing) {
            // The held client closes after the follow up echo has also been checked
            int8_t closeResult = call Transport.close(connection->socketDescriptor);
            if (closeResult == SUCCESS || call Transport.status(connection->socketDescriptor) == SOCKET_STATUS_FIN_WAIT
                || call Transport.status(connection->socketDescriptor) == SOCKET_STATUS_TIME_WAIT) {
                connection->isClosing = TRUE;
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_VALIDATED bytes=256+4 close=requested\n", TOS_NODE_ID, connection->socketDescriptor);
            } else
                dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu CLOSE_RETRY result=%d\n", TOS_NODE_ID, connection->socketDescriptor, closeResult);
        }
    }

    // reads at most 32 bytes, stores those bytes in the pending buffer, and writes them back
    void serviceServerConnection(app_connection_t *connection) {
        uint8_t receivedBytesBuffer[SERVER_ECHO_CHUNK], index;
        int16_t ioResult;

        if (call Transport.status(connection->socketDescriptor) >= SOCKET_STATUS_FAILED) {
            // Drop only this app record when its transport connection is finished or failed
            dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu SERVER_CLOSED\n", TOS_NODE_ID, connection->socketDescriptor);
            memset(connection, 0, sizeof(app_connection_t));
            return;
        }

        if (connection->pendingOffset < connection->pendingLength) {
            // Drain the unsent part of the previous echo b4 reading more input
            uint8_t requested = connection->pendingLength - connection->pendingOffset;
            ioResult = call Transport.write(connection->socketDescriptor, &connection->pendingEchoBuffer[connection->pendingOffset], requested);

            if (ioResult > 0) {
                connection->serverEchoBytesAccepted += ioResult;
                dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu ECHO_WRITE requested=%hhu accepted=%hd\n", TOS_NODE_ID, connection->socketDescriptor, requested, ioResult);
            }

            if (ioResult > 0)
                connection->pendingOffset += ioResult;

            if (connection->pendingOffset < connection->pendingLength)
                return;

            connection->pendingOffset = 0;
            connection->pendingLength = 0;
        }

        if (connection->remoteNode == pausedClientNode && connection->remotePort == pausedClientPort && isPauseArmed) {
            // Leave bytes in transport's receive ring so its advertised window can shrink
            if (!connection->hasLoggedAppPause) {
                connection->hasLoggedAppPause = TRUE;
                dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu APP_READ_PAUSED remote=%hu:%hhu\n", TOS_NODE_ID, connection->socketDescriptor, connection->remoteNode, connection->remotePort);
            }
            return;
        }

        connection->hasLoggedAppPause = FALSE;
        // Each accepted socket reads independently, in chunks no larger than the echo buffer
        ioResult = call Transport.read(connection->socketDescriptor, receivedBytesBuffer, SERVER_ECHO_CHUNK);

        if (ioResult == SOCKET_EOF && !connection->hasReportedEof) {
            // read reports End of File only after buffered bytes drain
            connection->hasReportedEof = TRUE;
            dbg(PROJECT4_SOCKET_CHANNEL, "node=%hu fd=%hhu EOF after-drain\n", TOS_NODE_ID, connection->socketDescriptor);
            dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu SERVER_RESULT received=%hu echoAccepted=%hu status=%s\n", TOS_NODE_ID, connection->socketDescriptor, connection->serverBytesRead, connection->serverEchoBytesAccepted, (connection->serverBytesRead == connection->serverEchoBytesAccepted) ? "OK" : "FAIL");
        }

        if (ioResult > 0) {
            // Retain this read for echoing and count message boundaries across read chunks
            connection->serverBytesRead += ioResult;
            connection->pendingLength = ioResult;
            connection->pendingOffset = 0;

            for (index = 0; index < ioResult; index++) {
                connection->pendingEchoBuffer[index] = receivedBytesBuffer[index];
                connection->messageByteCount++;

                if (receivedBytesBuffer[index] == 10) {
                    dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu MESSAGE_BOUNDARY bytes=%hu\n", TOS_NODE_ID, connection->socketDescriptor, connection->messageByteCount);
                    connection->messageByteCount = 0;
                }
            }
            dbg(PROJECT4_APP_CHANNEL, "node=%hu fd=%hhu READ count=%hd data=%.*s\n", TOS_NODE_ID, connection->socketDescriptor, ioResult, ioResult, receivedBytesBuffer);
        }
    }

    // Each tick accepts ready connections, then visits each active app slot once
    event void AppTimer.fired() {
        uint8_t index; acceptReadyConnections();
        for (index = 0; index < APP_CONNECTION_CAPACITY; index++) {
            if (appConnections[index].isActive) {
                if (appConnections[index].isClient)
                    serviceClientConnection(&appConnections[index]);
                else
                    serviceServerConnection(&appConnections[index]);
            }
        }
    }
}
