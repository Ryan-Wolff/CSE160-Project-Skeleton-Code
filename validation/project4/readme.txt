PROJECT 4: STREAM SOCKET ECHO DEMONSTRATION
===========================================

This folder documents and demonstrates the Project 4 stream-socket
implementation. Run the checked demonstrations from the repository root in
the course Docker image after building with `make micaz sim`:

    python validation/project4/test_scenario_a.py
    python validation/project4/test_scenario_b.py
    python validation/project4/test_scenario_c.py

Each script runs TOSSIM, checks the required evidence, exits nonzero if a
check fails, and writes a compact log under validation/project4/logs/. The
committed scenario-a.log, scenario-b.log, and scenario-c.log are verified
examples. Full simulator logs are also generated locally as scenario-X.full.log.

SOCKET INTERFACE AND RESULTS
----------------------------

    socket() -> socket_t
    bind(fd, socket_addr_t *local) -> int8_t
    listen(fd) -> int8_t
    accept(listenFd) -> int16_t
    connect(fd, socket_addr_t *remote) -> int8_t
    write(fd, uint8_t *buffer, uint16_t length) -> int16_t
    read(fd, uint8_t *buffer, uint16_t capacity) -> int16_t
    close(fd) -> int8_t
    closeListener(fd) -> int8_t
    status(fd) -> uint8_t
    isEOF(fd) -> error_t
    peer(fd, uint16_t *node, uint8_t *port) -> error_t
    setStreamMode(fd) -> error_t
    release(fd) -> error_t

SUCCESS is 0; helper commands with `error_t` return SUCCESS or FAIL. socket()
returns a descriptor 0..5, or 255 when the table is
full. For positive-length read/write, a positive result is the byte count;
zero is reserved for a zero-length request. Signed results are:

    -1 SOCKET_WOULD_BLOCK   Try again later; accept has no ready child,
                            read has no data yet, or write has no room.
    -2 SOCKET_INVALID       Descriptor is not allocated or is out of range.
    -3 SOCKET_BAD_STATE     Address, argument, or operation state is invalid.
    -4 SOCKET_ADDR_IN_USE   Local endpoint or connection tuple is occupied.
    -5 SOCKET_NO_RESOURCES  Reserved result; socket-table exhaustion uses 255.
    -6 SOCKET_CONN_FAILED   Asynchronous connection failure (also status 254).
    -7 SOCKET_EOF           Peer FIN received and buffered data drained.

status(fd) returns CLOSED=0, LISTEN=1, SYN_SENT=2, SYN_RCVD=3, OPEN=4,
FIN_WAIT=5, TIME_WAIT=6, failed=254, or invalid=255. connect() returning
SUCCESS means setup started; check status later for OPEN or failure. close()
on a connected socket requests graceful FIN and preserves queued output. A
connected descriptor remains allocated through TIME_WAIT (15 seconds) and is
then reclaimed. Closing a listener stops new accepts without closing children
already returned by accept(). release() is an optional hard cleanup for an
empty CLOSED record; it does not bypass TIME_WAIT. isEOF() returns SUCCESS
only after peer FIN and receive-buffer drain, otherwise FAIL. peer() fills the
remote node and port or returns FAIL. setStreamMode() configures the longer
stream retry policy. listen(fd)
has no backlog argument in the supplied interface; it uses a fixed backlog of
two. SOCKET_NO_RESOURCES is defined but unused by the current API operations.

CAPACITIES
----------

Each node has six descriptor/connection records total (MAX_CONNECTION_RECORDS
= 6); a listener also occupies one record. One listener can track at most two
unaccepted handshakes or completed connections at a time (backlog 2). The
acceptance queue is represented by table state, not a separate queue: each
incoming record stores listenerId and appAccepted. Records have independent
128-byte circular send and receive buffers. The echo server keeps one 32-byte
pending-echo buffer per accepted application connection. With one listener,
the required listener plus two accepted sockets uses three of the six records.

MESSAGE FORMAT
--------------

The primary message is exactly 256 bytes. Offsets 0..6 are the seven printable
ASCII bytes `P4[T]: `, where T is the one-character connection tag. Offsets
7..254 are 248 printable bytes, each computed as:

    byte(offset) = '!' + ((offset * 17 + ASCII(T)) % 90)

Offset 255 is one ASCII line feed (LF, decimal 10). No NUL and no other
newline occur in the primary message. Tags are printable ASCII. The client
checks every echoed byte at its stream offset and reports success only after
all 256 match. Scenario A's held socket then sends exactly four bytes,
`R[T]!` followed by LF, and checks that reply before graceful close.

TOPOLOGY AND NOISE
------------------

Use topo/project4.topo: four nodes, with bidirectional links 1-2, 2-3, and
2-4 (each direction has gain -54.0). Node 2 forwards between endpoints. Use
noise/no_noise.txt; the Project 4 scripts add no packet loss. Each run allows
35 seconds for routing convergence and pings the actual test endpoints before
opening sockets.

SCENARIO COMMAND SEQUENCES
--------------------------

All operations below are injected through TestSim's cmdStream* helpers. The
provided test_scenario_*.py scripts execute the sequences and waits as written
in project4Test.py.

A — one client, one listener, two simultaneous streams (plus reuse):
    cmdStreamServer(3, 41)
    cmdStreamClient(1, 10, 3, 41, 'A')
    cmdStreamClient(1, 11, 3, 41, 'B')
    cmdStreamHold(1, 10)
    [wait 5 simulated seconds for both handshakes]
    cmdStreamPause(3, 41, 1, 11)
    cmdStreamStart(1, 10); cmdStreamStart(1, 11)
    [keep port 11 paused for 1000 seconds; check its window reaches zero]
    cmdStreamResume(3, 41, 1, 11)
    [wait 900 seconds; port 11 completes and closes]
    cmdStreamContinue(1, 10)       # four-byte second message on held stream
    [wait 120 seconds for cleanup]
    cmdStreamClient(1, 12, 3, 41, 'C')
    [wait 5 seconds, then cmdStreamStart(1, 12); run 1600 seconds]

B — one client, two servers, same server port:
    cmdStreamServer(3, 41); cmdStreamServer(4, 41)
    cmdStreamClient(1, 10, 3, 41, 'D')
    cmdStreamClient(1, 11, 4, 41, 'E')
    [wait 5 seconds for both handshakes]
    cmdStreamStart(1, 10); cmdStreamStart(1, 11)
    [run 1600 seconds]

C — two clients reusing local port 10, one listener:
    cmdStreamServer(3, 41)
    cmdStreamClient(1, 10, 3, 41, 'F')
    cmdStreamClient(4, 10, 3, 41, 'G')
    [wait 5 seconds for both handshakes]
    cmdStreamPause(3, 41, 4, 10)
    cmdStreamStart(1, 10); cmdStreamStart(4, 10)
    [keep node 4 paused for 800 seconds; node 1 completes]
    cmdStreamResume(3, 41, 4, 10)
    [run 1000 seconds]

VALIDATION RESULTS
------------------

The checked scripts passed in gifted_tesla after `make micaz sim`:

Scenario   Verified outcomes
--------   ---------------------------------------------------------------
A          Two distinct children accepted by 3:41; both streams overlap;
           node 1 completes while peer 1:11's receive window is zero;
           256-byte echo from B, 260 bytes (256 + 4) on held A, then a
           third 256-byte connection succeeds after TIME_WAIT capacity reuse.
B          Concurrent 1:10 -> 3:41 and 1:11 -> 4:41; both server totals
           and both client validations report exactly 256 bytes.
C          1:10 and 4:10 are distinguished by node address at listener
           3:41; node 1 completes while node 4's receive window is zero;
           node 4 completes after resume. Both echoes are 256 bytes.

Each run also confirmed an observed partial positive write (31 requested,
16 accepted in the sample traces), 7-byte and 19-byte read capacities,
would-block separately from drained EOF, valid route pings, no echo mismatch,
occupied-bind rejection, invalid-descriptor rejection, empty-accept would-block,
descriptor exhaustion, exact server byte totals, and graceful TIME_WAIT cleanup.
See logs/scenario-a.log, logs/scenario-b.log, and logs/scenario-c.log for
concise checks and timestamped evidence.
