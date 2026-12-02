#ifndef __SOCKET_H__
#define __SOCKET_H__

enum {
    MAX_CONNECTION_RECORDS = 6,
    MAX_NUM_OF_SOCKETS = MAX_CONNECTION_RECORDS,
    SOCKET_BACKLOG_MAX = 2,
    ROOT_SOCKET_ADDR = 255,
    ROOT_SOCKET_PORT = 255,
    SOCKET_BUFFER_SIZE = 128,
};

enum socket_result {
    SOCKET_WOULD_BLOCK = -1,
    SOCKET_INVALID = -2,
    SOCKET_BAD_STATE = -3,
    SOCKET_ADDR_IN_USE = -4,
    SOCKET_NO_RESOURCES = -5,
    SOCKET_CONN_FAILED = -6,
    SOCKET_EOF = -7
};

enum {
    SOCKET_STATUS_FAILED = 254,
    SOCKET_STATUS_INVALID = 255
};

enum {
    SOCKET_FD_NONE = 255
};

enum {
    SOCKET_STATUS_CLOSED = 0,
    SOCKET_STATUS_LISTEN = 1,
    SOCKET_STATUS_SYN_SENT = 2,
    SOCKET_STATUS_SYN_RCVD = 3,
    SOCKET_STATUS_OPEN = 4,
    SOCKET_STATUS_FIN_WAIT = 5,
    SOCKET_STATUS_TIME_WAIT = 6
};

enum socket_state{
    CLOSED,
    LISTEN,
    ESTABLISHED,
    SYN_SENT,
    SYN_RCVD,
};


typedef nx_uint8_t nx_socket_port_t;
typedef uint8_t socket_port_t;

// socket_addr_t is a simplified version of an IP connection.
typedef nx_struct socket_addr_t{
    nx_socket_port_t port;
    nx_uint16_t addr;
}socket_addr_t;


// File descripter id. Each id is associated with a socket_store_t
typedef uint8_t socket_t;

// State of a socket. 
typedef struct socket_store_t{
    uint8_t flag;
    enum socket_state state;
    socket_port_t src;
    socket_addr_t dest;

    // This is the sender portion.
    uint8_t sendBuff[SOCKET_BUFFER_SIZE];
    uint8_t lastWritten;
    uint8_t lastAck;
    uint8_t lastSent;

    // This is the receiver portion
    uint8_t rcvdBuff[SOCKET_BUFFER_SIZE];
    uint8_t lastRead;
    uint8_t lastRcvd;
    uint8_t nextExpected;

    uint16_t RTT;
    uint8_t effectiveWindow;
}socket_store_t;

#endif
