\ Hardware-free adapter checks; no viewer, USB device or equipment is opened.
include %idir%\Tab5Terminal.f
NEED simple-tester

: Tab5.test-reply { generation char -- }
\ Construct the host's fixed generation-tagged OperatorKey message payload.
    Tab5.receive-buffer 4116 erase
    6 Tab5.receive-buffer 6 + w!
    generation Tab5.receive-buffer 20 + !
    Tab5.generation-high Tab5.receive-buffer 24 + !
    char Tab5.receive-buffer 28 + c!
    9 Tab5.accept-reply
;

Tstart
T{ vt.operator-key? }T false ==
T{ vt.operator-key }T 0 ==
Tab5.buttons
'C' s" Continue" Tab5.button
'X' s" Cancel" Tab5.button
T{ Tab5.layout-count }T 2 ==
Tab5.generation 'C' Tab5.test-reply
T{ Tab5.key? }T true ==
T{ Tab5.key? }T true ==
T{ Tab5.key }T 'C' ==
T{ Tab5.key? }T false ==
Tab5.generation 1- 'X' Tab5.test-reply
T{ Tab5.pending-key }T 0 ==
Tab5.generation '?' Tab5.test-reply
T{ Tab5.pending-key }T 0 ==
Tab5.generation 'X' Tab5.test-reply
Tab5.buttons
T{ Tab5.pending-key }T 0 ==
T{ Tab5.layout-count }T 0 ==
Tab5.generation 1- 'X' Tab5.test-reply
T{ Tab5.pending-key }T 0 ==
Tab5.disconnect
T{ vt.operator-key? }T false ==
Tend
