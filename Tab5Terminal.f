\ Optional TAB5 telegram/button connection. The existing viewer host owns USB;
\ this module connects only to its loopback TCP endpoint. It forwards .T>
\ text and supplies button characters through standard KEY?/KEY while leaving
\ ordinary terminal output and redirected command input separate.
\
\ Messages use the viewer's AIPV little-endian framing. A layout owns its
\ generation-tagged replies: late characters from previous prompts are
\ discarded. No equipment or interpreter commands
\ are sent by the viewer.
NEED ForthVT100
NEED network
Library: ws2_32.dll
AliasedExtern: Tab5.socket-connect int PASCAL connect( SOCKET s, void * name, int namelen );
Library: KERNEL32.DLL
Extern: void PASCAL GetSystemTimeAsFileTime( void * filetime );

0 value Tab5.handle
47651 value Tab5.port
0 value Tab5.COM                    \ USB port published for the single viewer host.
47651 value Tab5.telegram-port      \ Configured local viewer endpoint.
0 value Tab5.installed
0 value Tab5.generation
0 value Tab5.generation-high
0 value Tab5.pending-key
0 value Tab5.layout-count
5 value Tab5.layout-used
0 value Tab5.original-key
0 value Tab5.original-key?
0 value Tab5.original-telegram
0 value Tab5.original-operator-key
0 value Tab5.original-operator-key?
create Tab5.layout 512 allot
create Tab5.send-buffer 4116 allot
create Tab5.receive-buffer 4116 allot
create Tab5.text-buffer 1024 allot
create Tab5.address 16 allot
create Tab5.generation-bytes 8 allot
create Tab5.button-wire 64 allot
0 value Tab5.received
0 value Tab5.sequence

: Tab5.disconnect ( -- )
\ Restore exactly the actions installed before connection and release only this
\ TCP client. The viewer, its preview stream and equipment remain untouched.
    Tab5.installed if
        Tab5.original-key TO-DO KEY
        Tab5.original-key? TO-DO KEY?
        Tab5.original-telegram TO-DO vt.telegram
        Tab5.original-operator-key TO-DO vt.operator-key
        Tab5.original-operator-key? TO-DO vt.operator-key?
        0 -> Tab5.installed
    then
    Tab5.handle if Tab5.handle closesocket drop 0 -> Tab5.handle then
    0 -> Tab5.pending-key
    0 -> Tab5.received
;

: Tab5.send { caddr u kind | sent started count -- sent? }
\ Copy a bounded packet before writing so callers may reuse their text/layout.
\ A failed write disconnects normally; no retries or equipment recovery occur.
    Tab5.handle 0= if false exit then
    u 4096 > if s" TAB5 message exceeds local limit" .E> false exit then
    Tab5.send-buffer 20 erase
    s" AIPV" drop Tab5.send-buffer 4 move
    1 Tab5.send-buffer 4 + w!
    kind Tab5.send-buffer 6 + w!
    Tab5.sequence 1+ dup -> Tab5.sequence Tab5.send-buffer 8 + !
    u Tab5.send-buffer 12 + !
    caddr Tab5.send-buffer 20 + u move
    0 -> sent ticks -> started
    begin sent u 20 + < while
        Tab5.handle Tab5.send-buffer sent + u 20 + sent - 0 send -> count
        count 0> if sent count + -> sent else
            count -1 = if WSAGetLastError 10035 = else false then
            ticks started - 1000 < and if 1 ms else
                Tab5.disconnect s" TAB5 connection closed" .E> false exit
            then
        then
    repeat
    true
;

: Tab5.telegram { caddr u | used char previous -- }
\ Forward only explicitly designated telegram text. Local .T> output is
\ already complete and remains visible if no display host is connected.
\ Normalize CRLF and bare CR to LF for the viewer's plain-text protocol.
    Tab5.handle 0= if exit then
    u 4096 > if s" TAB5 message exceeds local limit" .E> exit then
    0 -> used 0 -> previous
    u 0 ?do
        caddr i + c@ -> char
        char 10 = previous 13 = and 0= if
            used 1024 >= if s" TAB5 telegram exceeds text limit" .E> unloop exit then
            char 13 = if 10 else char then Tab5.text-buffer used + c!
            used 1+ -> used
        then
        char -> previous
    loop
    Tab5.text-buffer used $104 Tab5.send drop
;

: Tab5.buttons { | low high -- }
\ Start a new response layout and invalidate unread replies from the old prompt.
\ Timestamp-based 64-bit IDs also remain fresh when Forth reconnects to an
\ already-running host. Ensure strict local increase within one clock tick.
    Tab5.generation-bytes GetSystemTimeAsFileTime
    Tab5.generation-bytes @ -> low
    Tab5.generation-bytes 4 + @ -> high
    Tab5.generation Tab5.generation-high low high d< if
        low -> Tab5.generation high -> Tab5.generation-high
    else
        Tab5.generation Tab5.generation-high 1 0 d+
        -> Tab5.generation-high -> Tab5.generation
    then
    0 -> Tab5.pending-key
    0 -> Tab5.layout-count
    5 -> Tab5.layout-used
;

: Tab5.button { char caddr u -- }
\ Append one printable ASCII response and UTF-8 label (1..48 bytes), up to six
\ buttons. Characters are data for KEY, never source text evaluated by Forth.
    Tab5.layout-count 6 >= u 1 49 within 0= or
    char 32 127 within 0= or if
        s" TAB5 button requires printable ASCII, 1..48 label bytes, at most six buttons" .E>
        exit
    then
    char Tab5.layout Tab5.layout-used + c!
    u Tab5.layout Tab5.layout-used + 1+ c!
    caddr Tab5.layout Tab5.layout-used + 2 + u move
    Tab5.layout-used u 2 + + -> Tab5.layout-used
    Tab5.layout-count 1+ -> Tab5.layout-count
;

: Tab5.show-buttons { | offset size -- }
\ Publish an atomic replacement layout. Zero buttons clears the old controls.
    Tab5.generation-bytes 8 erase
    Tab5.generation Tab5.generation-bytes !
    Tab5.generation-high Tab5.generation-bytes 4 + !
    Tab5.generation-bytes 8 $105 Tab5.send 0= if exit then
    5 -> offset
    Tab5.layout-count 0 ?do
        Tab5.layout offset + 1+ c@ -> size
        Tab5.layout offset + c@ Tab5.button-wire c!
        Tab5.layout offset + 2 + Tab5.button-wire 1+ size move
        Tab5.button-wire size 1+ $106 Tab5.send 0= if unloop exit then
        offset size 2 + + -> offset
    loop
    0 0 $107 Tab5.send drop
;

: Tab5.accept-reply { size | char -- }
\ Admit a single current-layout character only if it belongs to a configured
\ button. This rejects stale or malformed local replies without consuming stdin.
    size 9 <> if exit then
    Tab5.receive-buffer 6 + w@ 6 <> if exit then
    Tab5.receive-buffer 20 + @ Tab5.generation <> if exit then
    Tab5.receive-buffer 24 + @ Tab5.generation-high <> if exit then
    Tab5.receive-buffer 28 + c@ -> char
    5 Tab5.layout-count 0 ?do
        dup Tab5.layout + c@ char = if
            drop char -> Tab5.pending-key unloop exit
        then
        dup Tab5.layout + 1+ c@ 2 + +
    loop drop
;

: Tab5.poll { | count target -- }
\ Assemble available byte-stream fragments without blocking. At most one key is
\ exposed at a time; partial headers/payloads remain buffered for a later poll.
    Tab5.handle 0= Tab5.pending-key 0<> or if exit then
    begin
        Tab5.handle 0= if exit then
        Tab5.received 20 < if 20 else
            Tab5.receive-buffer 12 + @ dup 4097 u< 0= if
                drop Tab5.disconnect exit
            then 20 +
        then -> target
        Tab5.handle Tab5.receive-buffer Tab5.received + target Tab5.received - 0 recv -> count
        count -1 = if
            WSAGetLastError 10035 <> if Tab5.disconnect then exit
        then
        count 0= if Tab5.disconnect exit then
        Tab5.received count + -> Tab5.received
        Tab5.received 20 >= if
            Tab5.receive-buffer 4 s" AIPV" compare 0<>
            Tab5.receive-buffer 4 + w@ 1 <> or if
                Tab5.disconnect exit
            then
            Tab5.receive-buffer 12 + @ dup 4097 u< 0= if
                drop Tab5.disconnect exit
            then
            dup 20 + Tab5.received = if
                Tab5.accept-reply
                0 -> Tab5.received
                Tab5.pending-key if exit then
            else drop then
        then
    again
;

: Tab5.key? ( -- flag )
\ Check the operator queue without consuming its pending character.
    Tab5.poll
    Tab5.pending-key 0<>
;

: Tab5.key ( -- char )
\ Consume the character previously reported ready by Tab5.key?.
    Tab5.pending-key 0 -> Tab5.pending-key
;

: Tab5.merged-key? ( -- flag )
\ Preserve ordinary keyboard readiness while adding TAB5 response readiness.
    Tab5.key? if true else Tab5.original-key? execute then
;

: Tab5.merged-key ( -- char )
\ Wait for either a display character or the original input device. Poll the
\ original device before its blocking KEY so TAB5 remains responsive meanwhile.
    begin
        Tab5.key? if Tab5.key exit then
        Tab5.original-key? execute if Tab5.original-key execute exit then
        10 ms
    again
;

: Tab5.connect { | nonblocking -- connected? }
\ Connect explicitly after starting the viewer's telegram-port option. Failure
\ leaves the existing terminal actions intact. Calling twice does not nest hooks.
    Tab5.handle if true exit then
    2 1 6 socket
    dup -1 = if
        drop s" TAB5 socket unavailable" .E> false exit
    then -> Tab5.handle
    Tab5.address 16 erase
    2 Tab5.address w!
    Tab5.port htons Tab5.address 2 + w!
    z" 127.0.0.1" inet_addr Tab5.address 4 + !
    Tab5.handle Tab5.address 16 Tab5.socket-connect if
        Tab5.disconnect s" TAB5 viewer telegram endpoint unavailable" .E> false exit
    then
    1 -> nonblocking
    Tab5.handle FIONBIO addr nonblocking ioctlsocket if
        Tab5.disconnect s" TAB5 socket configuration failed" .E> false exit
    then
    ACTION-OF KEY -> Tab5.original-key
    ACTION-OF KEY? -> Tab5.original-key?
    ACTION-OF vt.telegram -> Tab5.original-telegram
    ACTION-OF vt.operator-key -> Tab5.original-operator-key
    ACTION-OF vt.operator-key? -> Tab5.original-operator-key?
    ASSIGN Tab5.merged-key TO-DO KEY
    ASSIGN Tab5.merged-key? TO-DO KEY?
    ASSIGN Tab5.telegram TO-DO vt.telegram
    ASSIGN Tab5.key TO-DO vt.operator-key
    ASSIGN Tab5.key? TO-DO vt.operator-key?
    -1 -> Tab5.installed
    0 -> Tab5.received
    Tab5.buttons Tab5.show-buttons
    Tab5.handle 0<>
;

: Tab5.configure ( -- )
\ Apply the configured endpoint for the next connection; changing a live host's
\ port requires an explicit remove/add and a corresponding host restart.
    Tab5.telegram-port -> Tab5.port
;

: Tab5.add ( -- )
\ Attach the configured viewer endpoint, like other add-device words. The
\ viewer owns USB; this installs only telegram and character-input hooks.
    Tab5.configure Tab5.connect drop
;

: Tab5.remove ( -- )
\ Release this operator connection and restore terminal hooks, not the USB host.
    Tab5.disconnect
;

: Tab5.check ( -- )
\ Report the local viewer connection without claiming a physical USB handshake.
\ USB readiness and frame acknowledgements remain the viewer host's reports.
    Tab5.poll
    s" TAB5 viewer" panel{
    s" Telegram port" Tab5.telegram-port (.) .field
    s" Connection" Tab5.handle if s" connected" else s" disconnected" then .field
    s" USB status" s" See viewer host" .field
    }panel
;

: add-touchscreen ( -- )
\ Attach the configured TAB5 through the generic operator-display lifecycle.
    Tab5.add
;

: remove-touchscreen ( -- )
\ Release the operator display without stopping its external USB-owning host.
    Tab5.remove
;

: configure-touchscreen ( -- )
\ Apply this display's configured endpoint for its next connection.
    Tab5.configure
;

: check-touchscreen ( -- )
\ Report this display connection; physical USB status remains the host's responsibility.
    Tab5.check
;
