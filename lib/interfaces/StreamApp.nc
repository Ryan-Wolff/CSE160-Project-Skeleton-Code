interface StreamApp {
    command error_t listenServer(uint16_t node, uint8_t port);
    command error_t openClient(uint16_t node, uint8_t localPort, uint16_t peer, uint8_t peerPort, uint8_t tag);
    command error_t start(uint16_t node, uint8_t localPort);
    command error_t hold(uint16_t node, uint8_t localPort);
    command error_t continueWithShortMessage(uint16_t node, uint8_t localPort);
    command error_t pause(uint16_t server, uint8_t serverPort, uint16_t client, uint8_t clientPort, bool paused);
}
