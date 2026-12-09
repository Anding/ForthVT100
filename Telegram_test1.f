\ Telegrams always reach the optional plain-text sink, independently of the
\ terminal's reporting level. The sink receives the caller's exact text; no
\ colour sequences, severity prefix or report-level changes are introduced.
NEED ForthVT100
NEED simple-tester

ACTION-OF vt.telegram value telegram.test.original
report.level value telegram.test.level
s" " $value telegram.test.message
0 value telegram.test.calls

: telegram.test.receive ( caddr u -- )
\ Retain the forwarded text so simple-tester can compare its complete value.
    $-> telegram.test.message
    telegram.test.calls 1+ -> telegram.test.calls
;

ASSIGN telegram.test.receive TO-DO vt.telegram
Tstart
SILENT-RUNNING
s" Lock screws, then confirm." .T>
T{ telegram.test.calls }T 1 ==
T{ telegram.test.message s" Lock screws, then confirm." compare }T 0 ==
T{ report.level }T 0 ==
\ Normal/diagnostic/error output is not implicitly promoted to a telegram.
s" Ordinary" .>
s" Diagnostic" .D>
s" Error" .E>
T{ telegram.test.calls }T 1 ==
DIAGNOSTICS
s" Completed." .T>
T{ telegram.test.calls }T 2 ==
T{ telegram.test.message s" Completed." compare }T 0 ==
T{ report.level }T 3 ==
s" " .T>
T{ telegram.test.message nip }T 0 ==
T{ telegram.test.calls }T 3 ==
telegram.test.original TO-DO vt.telegram
telegram.test.level -> report.level
Tend
