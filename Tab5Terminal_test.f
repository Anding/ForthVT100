\ Hardware-free adapter checks; no viewer, USB device or equipment is opened.
include %idir%\Tab5Terminal.f
NEED simple-tester

: tab5.test-reply { generation char -- }
\ Construct the host's fixed generation-tagged OperatorKey message payload.
    tab5.receive-buffer 4116 erase
    6 tab5.receive-buffer 6 + w!
    generation tab5.receive-buffer 20 + !
    tab5.generation-high tab5.receive-buffer 24 + !
    char tab5.receive-buffer 28 + c!
    9 tab5.accept-reply
;

Tstart
T{ vt.operator-key? }T false ==
T{ vt.operator-key }T 0 ==
tab5-buttons
'C' s" Continue" tab5-button
'X' s" Cancel" tab5-button
T{ tab5.layout-count }T 2 ==
tab5.generation 'C' tab5.test-reply
T{ tab5.key? }T true ==
T{ tab5.key? }T true ==
T{ tab5.key }T 'C' ==
T{ tab5.key? }T false ==
tab5.generation 1- 'X' tab5.test-reply
T{ tab5.pending-key }T 0 ==
tab5.generation '?' tab5.test-reply
T{ tab5.pending-key }T 0 ==
tab5.generation 'X' tab5.test-reply
tab5-buttons
T{ tab5.pending-key }T 0 ==
T{ tab5.layout-count }T 0 ==
tab5.generation 1- 'X' tab5.test-reply
T{ tab5.pending-key }T 0 ==
tab5-disconnect
T{ vt.operator-key? }T false ==
Tend
