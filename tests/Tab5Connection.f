\ Run with tests\Test-Tab5Connection.ps1, which supplies a loopback-only fake
\ viewer. No serial port or imaging hardware participates in this regression.
[undefined] tab5-connect [if]
include %idir%\..\Tab5Terminal.f
[then]
NEED simple-tester

ACTION-OF KEY value tab5.test.original-key
ACTION-OF KEY? value tab5.test.original-key?
ACTION-OF vt.telegram value tab5.test.original-telegram

: tab5.test-wait { | started -- ready? }
\ Bound a network readiness check while allowing fragmented packets to arrive.
    ticks -> started
    begin
        vt.operator-key? if true exit then
        ticks started - 3000 >= if false exit then
        5 ms
    again
;

: tab5.test-drop-wait { | started -- }
\ Let the nonblocking poll observe the fake viewer closing its TCP connection.
    ticks -> started
    begin
        tab5.poll
        tab5.handle 0= if exit then
        ticks started - 3000 >= if exit then
        5 ms
    again
;

Tstart
tab5.port -> Tab5.telegram-port
[defined] tab5-device [if]
\ Exercise the common lifecycle with every equipment device disabled.
OFF -> camera-device OFF -> wheel-device OFF -> focuser-device
OFF -> mount-device OFF -> lightbox-device ON -> tab5-device
T{ connect tab5.handle 0<> }T true ==
configure check .devices
[else]
T{ add-tab5 tab5.handle 0<> }T true ==
[then]
tab5-buttons
'C' s" Continue" tab5-button
'X' s" Cancel" tab5-button
tab5-show-buttons
SILENT-RUNNING
s" Confirm locking screws." .T>
T{ tab5.test-wait }T true ==
T{ KEY? }T true ==
T{ KEY? }T true ==
T{ KEY }T 'C' ==
\ A new layout invalidates the first prompt even if a delayed packet arrives.
tab5-buttons
'X' s" Stop" tab5-button
tab5-show-buttons
T{ tab5.test-wait }T true ==
[defined] expose.keyboard [if]
\ Imaging monitors must accept display keys without reading redirected stdin.
T{ expose.keyboard }T 'X' ==
[else]
T{ vt.operator-key }T 'X' ==
[then]
s" Test finished." .T>
tab5.test-drop-wait
T{ tab5.handle }T 0 ==
T{ ACTION-OF KEY }T tab5.test.original-key ==
T{ ACTION-OF KEY? }T tab5.test.original-key? ==
T{ ACTION-OF vt.telegram }T tab5.test.original-telegram ==
T{ vt.operator-key? }T false ==
[defined] tab5-device [if] disconnect [else] remove-tab5 [then]
T{ tab5.handle }T 0 ==
0 -> tab5.port
T{ tab5-connect }T false ==
T{ ACTION-OF KEY }T tab5.test.original-key ==
T{ ACTION-OF KEY? }T tab5.test.original-key? ==
STANDARD-OUTPUT
Tend
