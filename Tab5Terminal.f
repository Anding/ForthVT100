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
AliasedExtern: tab5.socket-connect int PASCAL connect( SOCKET s, void * name, int namelen );
Library: KERNEL32.DLL
Extern: void PASCAL GetSystemTimeAsFileTime( void * filetime );

0 value tab5.handle
47651 value tab5.port
0 value Tab5.COM                    \ USB port published for the single viewer host.
47651 value Tab5.telegram-port      \ Configured local viewer endpoint.
0 value tab5.installed
0 value tab5.generation
0 value tab5.generation-high
0 value tab5.pending-key
0 value tab5.layout-count
5 value tab5.layout-used
0 value tab5.original-key
0 value tab5.original-key?
0 value tab5.original-telegram
0 value tab5.original-operator-key
0 value tab5.original-operator-key?
create tab5.layout 512 allot
create tab5.send-buffer 4116 allot
create tab5.receive-buffer 4116 allot
create tab5.address 16 allot
create tab5.generation-bytes 8 allot
create tab5.button-wire 64 allot
0 value tab5.received
0 value tab5.sequence

: tab5-disconnect ( -- )
\ Restore exactly the actions installed before connection and release only this
\ TCP client. The viewer, its preview stream and equipment remain untouched.
    tab5.installed if
        tab5.original-key TO-DO KEY
        tab5.original-key? TO-DO KEY?
        tab5.original-telegram TO-DO vt.telegram
        tab5.original-operator-key TO-DO vt.operator-key
        tab5.original-operator-key? TO-DO vt.operator-key?
        0 -> tab5.installed
    then
    tab5.handle if tab5.handle closesocket drop 0 -> tab5.handle then
    0 -> tab5.pending-key
    0 -> tab5.received
;

: tab5.send { caddr u kind | sent started count -- sent? }
\ Copy a bounded packet before writing so callers may reuse their text/layout.
\ A failed write disconnects normally; no retries or equipment recovery occur.
    tab5.handle 0= if false exit then
    u 4096 > if s" TAB5 message exceeds local limit" .E> false exit then
    tab5.send-buffer 20 erase
    s" AIPV" drop tab5.send-buffer 4 move
    1 tab5.send-buffer 4 + w!
    kind tab5.send-buffer 6 + w!
    tab5.sequence 1+ dup -> tab5.sequence tab5.send-buffer 8 + !
    u tab5.send-buffer 12 + !
    caddr tab5.send-buffer 20 + u move
    0 -> sent ticks -> started
    begin sent u 20 + < while
        tab5.handle tab5.send-buffer sent + u 20 + sent - 0 send -> count
        count 0> if sent count + -> sent else
            count -1 = if WSAGetLastError 10035 = else false then
            ticks started - 1000 < and if 1 ms else
                tab5-disconnect s" TAB5 connection closed" .E> false exit
            then
        then
    repeat
    true
;

: tab5.telegram ( caddr u -- )
\ Forward only explicitly designated telegram text. Local .T> output is
\ already complete and remains visible if no display host is connected.
    $104 tab5.send drop
;

: tab5-buttons { | low high -- }
\ Start a new response layout and invalidate unread replies from the old prompt.
\ Timestamp-based 64-bit IDs also remain fresh when Forth reconnects to an
\ already-running host. Ensure strict local increase within one clock tick.
    tab5.generation-bytes GetSystemTimeAsFileTime
    tab5.generation-bytes @ -> low
    tab5.generation-bytes 4 + @ -> high
    tab5.generation tab5.generation-high low high d< if
        low -> tab5.generation high -> tab5.generation-high
    else
        tab5.generation tab5.generation-high 1 0 d+
        -> tab5.generation-high -> tab5.generation
    then
    0 -> tab5.pending-key
    0 -> tab5.layout-count
    5 -> tab5.layout-used
;

: tab5-button { char caddr u -- }
\ Append one printable ASCII response and UTF-8 label (1..48 bytes), up to six
\ buttons. Characters are data for KEY, never source text evaluated by Forth.
    tab5.layout-count 6 >= u 1 49 within 0= or
    char 32 127 within 0= or if
        s" TAB5 button requires printable ASCII, 1..48 label bytes, at most six buttons" .E>
        exit
    then
    char tab5.layout tab5.layout-used + c!
    u tab5.layout tab5.layout-used + 1+ c!
    caddr tab5.layout tab5.layout-used + 2 + u move
    tab5.layout-used u 2 + + -> tab5.layout-used
    tab5.layout-count 1+ -> tab5.layout-count
;

: tab5-show-buttons { | offset size -- }
\ Publish an atomic replacement layout. Zero buttons clears the old controls.
    tab5.generation-bytes 8 erase
    tab5.generation tab5.generation-bytes !
    tab5.generation-high tab5.generation-bytes 4 + !
    tab5.generation-bytes 8 $105 tab5.send 0= if exit then
    5 -> offset
    tab5.layout-count 0 ?do
        tab5.layout offset + 1+ c@ -> size
        tab5.layout offset + c@ tab5.button-wire c!
        tab5.layout offset + 2 + tab5.button-wire 1+ size move
        tab5.button-wire size 1+ $106 tab5.send 0= if unloop exit then
        offset size 2 + + -> offset
    loop
    0 0 $107 tab5.send drop
;

: tab5.accept-reply { size | char -- }
\ Admit a single current-layout character only if it belongs to a configured
\ button. This rejects stale or malformed local replies without consuming stdin.
    size 9 <> if exit then
    tab5.receive-buffer 6 + w@ 6 <> if exit then
    tab5.receive-buffer 20 + @ tab5.generation <> if exit then
    tab5.receive-buffer 24 + @ tab5.generation-high <> if exit then
    tab5.receive-buffer 28 + c@ -> char
    5 tab5.layout-count 0 ?do
        dup tab5.layout + c@ char = if
            drop char -> tab5.pending-key unloop exit
        then
        dup tab5.layout + 1+ c@ 2 + +
    loop drop
;

: tab5.poll { | count target -- }
\ Assemble available byte-stream fragments without blocking. At most one key is
\ exposed at a time; partial headers/payloads remain buffered for a later poll.
    tab5.handle 0= tab5.pending-key 0<> or if exit then
    begin
        tab5.handle 0= if exit then
        tab5.received 20 < if 20 else
            tab5.receive-buffer 12 + @ dup 4097 u< 0= if
                drop tab5-disconnect exit
            then 20 +
        then -> target
        tab5.handle tab5.receive-buffer tab5.received + target tab5.received - 0 recv -> count
        count -1 = if
            WSAGetLastError 10035 <> if tab5-disconnect then exit
        then
        count 0= if tab5-disconnect exit then
        tab5.received count + -> tab5.received
        tab5.received 20 >= if
            tab5.receive-buffer 4 s" AIPV" compare 0<>
            tab5.receive-buffer 4 + w@ 1 <> or if
                tab5-disconnect exit
            then
            tab5.receive-buffer 12 + @ dup 4097 u< 0= if
                drop tab5-disconnect exit
            then
            dup 20 + tab5.received = if
                tab5.accept-reply
                0 -> tab5.received
                tab5.pending-key if exit then
            else drop then
        then
    again
;

: tab5.key? ( -- flag )
\ Check the operator queue without consuming its pending character.
    tab5.poll
    tab5.pending-key 0<>
;

: tab5.key ( -- char )
\ Consume the character previously reported ready by tab5.key?.
    tab5.pending-key 0 -> tab5.pending-key
;

: tab5.merged-key? ( -- flag )
\ Preserve ordinary keyboard readiness while adding TAB5 response readiness.
    tab5.key? if true else tab5.original-key? execute then
;

: tab5.merged-key ( -- char )
\ Wait for either a display character or the original input device. Poll the
\ original device before its blocking KEY so TAB5 remains responsive meanwhile.
    begin
        tab5.key? if tab5.key exit then
        tab5.original-key? execute if tab5.original-key execute exit then
        10 ms
    again
;

: tab5-connect { | nonblocking -- connected? }
\ Connect explicitly after starting the viewer's telegram-port option. Failure
\ leaves the existing terminal actions intact. Calling twice does not nest hooks.
    tab5.handle if true exit then
    2 1 6 socket
    dup -1 = if
        drop s" TAB5 socket unavailable" .E> false exit
    then -> tab5.handle
    tab5.address 16 erase
    2 tab5.address w!
    tab5.port htons tab5.address 2 + w!
    z" 127.0.0.1" inet_addr tab5.address 4 + !
    tab5.handle tab5.address 16 tab5.socket-connect if
        tab5-disconnect s" TAB5 viewer telegram endpoint unavailable" .E> false exit
    then
    1 -> nonblocking
    tab5.handle FIONBIO addr nonblocking ioctlsocket if
        tab5-disconnect s" TAB5 socket configuration failed" .E> false exit
    then
    ACTION-OF KEY -> tab5.original-key
    ACTION-OF KEY? -> tab5.original-key?
    ACTION-OF vt.telegram -> tab5.original-telegram
    ACTION-OF vt.operator-key -> tab5.original-operator-key
    ACTION-OF vt.operator-key? -> tab5.original-operator-key?
    ASSIGN tab5.merged-key TO-DO KEY
    ASSIGN tab5.merged-key? TO-DO KEY?
    ASSIGN tab5.telegram TO-DO vt.telegram
    ASSIGN tab5.key TO-DO vt.operator-key
    ASSIGN tab5.key? TO-DO vt.operator-key?
    -1 -> tab5.installed
    0 -> tab5.received
    tab5-buttons tab5-show-buttons
    tab5.handle 0<>
;

: configure-tab5 ( -- )
\ Apply the configured endpoint for the next connection; changing a live host's
\ port requires an explicit remove/add and a corresponding host restart.
    Tab5.telegram-port -> tab5.port
;

: add-tab5 ( -- )
\ Attach the configured viewer endpoint, like other add-device words. The
\ viewer owns USB; this installs only telegram and character-input hooks.
    configure-tab5 tab5-connect drop
;

: remove-tab5 ( -- )
\ Release this operator connection and restore terminal hooks, not the USB host.
    tab5-disconnect
;

: check-tab5 ( -- )
\ Report the local viewer connection without claiming a physical USB handshake.
\ USB readiness and frame acknowledgements remain the viewer host's reports.
    tab5.poll
    s" TAB5 viewer" panel{
    s" Telegram port" Tab5.telegram-port (.) .field
    s" Connection" tab5.handle if s" connected" else s" disconnected" then .field
    s" USB status" s" See viewer host" .field
    }panel
;
