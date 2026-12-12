\ Run with tests\Test-Tab5Connection.ps1, which supplies a loopback-only fake
\ viewer. No serial port or imaging hardware participates in this regression.
[undefined] Tab5.connect [if]
include %idir%\..\Tab5Terminal.f
[then]
NEED simple-tester

ACTION-OF KEY value Tab5.test.original-key
ACTION-OF KEY? value Tab5.test.original-key?
ACTION-OF vt.telegram value Tab5.test.original-telegram

: Tab5.test-wait { | started -- ready? }
\ Bound a network readiness check while allowing fragmented packets to arrive.
    ticks -> started
    begin
        vt.operator-key? if true exit then
        ticks started - 3000 >= if false exit then
        5 ms
    again
;

: Tab5.test-drop-wait { | started -- }
\ Let the nonblocking poll observe the fake viewer closing its TCP connection.
    ticks -> started
    begin
        Tab5.poll
        Tab5.handle 0= if exit then
        ticks started - 3000 >= if exit then
        5 ms
    again
;

Tstart
Tab5.port -> Tab5.telegram-port
[defined] touchscreen-device [if]
\ Exercise the common lifecycle with every equipment device disabled.
OFF -> camera-device OFF -> wheel-device OFF -> focuser-device
OFF -> mount-device OFF -> lightbox-device ON -> touchscreen-device
T{ connect Tab5.handle 0<> }T true ==
configure check .devices
[else]
T{ add-touchscreen Tab5.handle 0<> }T true ==
[then]
Tab5.buttons
'C' s" Continue" Tab5.button
'X' s" Cancel" Tab5.button
Tab5.show-buttons
SILENT-RUNNING
s" Confirm locking screws." .T>
T{ Tab5.test-wait }T true ==
T{ KEY? }T true ==
T{ KEY? }T true ==
T{ KEY }T 'C' ==
\ A new layout invalidates the first prompt even if a delayed packet arrives.
Tab5.buttons
'X' s" Stop" Tab5.button
Tab5.show-buttons
T{ Tab5.test-wait }T true ==
[defined] expose.keyboard [if]
\ Imaging monitors must accept display keys without reading redirected stdin.
T{ expose.keyboard }T 'X' ==
[else]
T{ vt.operator-key }T 'X' ==
[then]
s" Test finished." .T>
Tab5.test-drop-wait
T{ Tab5.handle }T 0 ==
T{ ACTION-OF KEY }T Tab5.test.original-key ==
T{ ACTION-OF KEY? }T Tab5.test.original-key? ==
T{ ACTION-OF vt.telegram }T Tab5.test.original-telegram ==
T{ vt.operator-key? }T false ==
[defined] touchscreen-device [if] disconnect [else] remove-touchscreen [then]
T{ Tab5.handle }T 0 ==
0 -> Tab5.port
T{ Tab5.connect }T false ==
T{ ACTION-OF KEY }T Tab5.test.original-key ==
T{ ACTION-OF KEY? }T Tab5.test.original-key? ==
STANDARD-OUTPUT
Tend
