# ForthVT100

ForthVT100 is a presentation vocabulary for beautiful scrolling terminal
output. It provides ANSI/VT100 styling, transient status, semantic messages,
headings, panels, fields, progress displays, trees, bars, and streaming tables
while preserving clean text when stdout is redirected.

It is deliberately not a full-screen user-interface framework. Menus, windows,
dashboards, and screen ownership belong in applications such as an image
viewer, not in command-oriented Forth modules.

## Presentation modes

The package detects the VFX standard handles when loaded:

- terminal stdout enables colour, style, cursor control, and transient output;
- redirected stdout emits plain linear text without escape sequences;
- terminal stdin permits interactive cancellation;
- redirected stdin is never polled or flushed by presentation words.

Application code does not branch on the mode. These words are available for
tests and unusual embedding:

```forth
AUTO-PRESENTATION
TERMINAL-PRESENTATION
PLAIN-PRESENTATION
```

`AUTO-PRESENTATION` restores the mode detected from the process handles.
`CLS` remains available for interactive presentation and is a complete no-op
when stdout is redirected.

## Ordinary and filtered output

Ordinary Forth output remains appropriate:

```forth
." Unfiltered text" cr
```

The filtered output family supplies complete logical lines:

```forth
s" Camera connected" .>
s" SDK returned an error" .E>
s" Raw mount reply" .D>
```

`.E>` and `.D>` retain textual `[ERROR]` and `[DEBUG]` markers when colour is
unavailable. Reporting levels are:

```forth
DIAGNOSTICS
STANDARD-OUTPUT
JUST-ERRORS
SILENT-RUNNING
```

## Telegram output

`.T> ( caddr u -- )` prints an important, brief operator message regardless of `report.level`, including `SILENT-RUNNING`. It uses bold yellow styling on a terminal and ordinary text under redirection. Ordinary, diagnostic and error output keep their existing filtering.

```forth
s" Lock all four screws, then confirm." .T>
```

The `vt.telegram ( caddr u -- )` defer receives only the original message text, not terminal escape sequences. Its default action is `2drop`; an optional operator display can install a forwarding action without intercepting other terminal output. `vt.telegram-on` and `vt.telegram-off` control PC-terminal styling like the existing presentation words.

`vt.operator-key? ( -- flag )` and `vt.operator-key ( -- char )` provide the optional display's separate input queue. Their defaults report no input and return zero. Readiness does not consume a character; call the character word only after readiness. Exposure/wait monitors may poll this queue even when command stdin is redirected, then poll physical `KEY?`/`KEY` only when `vt.terminal-input` permits it. A connected terminal adapter also merges this queue into ordinary `KEY?`/`KEY` for interactive prompts.

`Tab5Terminal.f` is an explicitly loaded adapter for the AstroViewers TAB5 host's optional loopback TCP endpoint (default port 47651). It never opens USB. Its source documents the connection and response-layout words; AstroImagingInForth's command reference lists operator syntax. `Tab5.connect` installs the hooks only after connection, and `Tab5.disconnect` or host loss restores the preceding actions. `Tab5Terminal_test.f` checks queue/layout behavior; `tests\Test-Tab5Connection.ps1` exercises real loopback framing and standard input, with `-ImagingVocabulary` also checking redirected exposure input.

The hardware-specific interface uses the `Tab5.` namespace, including connection, configuration and button layouts. The generic device interface is `add-touchscreen`, `remove-touchscreen`, `configure-touchscreen` and `check-touchscreen`; these delegate to the TAB5 hardware implementation. `Tab5.telegram-port` configures the local endpoint; `Tab5.COM` is publication metadata for the USB-owning host. AstroImagingInForth integrates the device words through its `touchscreen-device` participation flag.

## Optional channel logs

File logging is independent of terminal presentation and is off by default:

```forth
s" E:\images\logs" $-> log.directory
LOG-ON
s" native-autofocus" s" locked 7 stars" log-line
LOG-OFF
```

Each channel appends to `<log.directory>\<channel>.log`. Every line is flushed
and the file is closed before `log-line` returns. Callers choose their channel
and message; the logger does not copy ordinary terminal output automatically.
The Win32 open-or-create operation is atomic and never truncates an existing
channel. An unavailable or locked channel reports an error and returns; it is
not misclassified as a missing file or retried with destructive creation.
Sizing, positioning, writing, flushing and closing failures also report and
return. Opened channels are closed even when a later operation fails.
Independent test hosts should use separate `log.directory` values.

## Transient status

`...>` creates or replaces one transient terminal line:

```forth
s" Exposing" ...>
s" Downloading" ...>
-...
```

`-...` erases an active status. Durable presentation words call it
automatically before printing. Both words are silent under redirection.

Numeric transient displays are also available:

```forth
42 100 .progress
s" Plate solving" 3 .spinner
```

`.countdown` shows a cancellable terminal countdown. When input or output is
redirected it waits silently and never inspects command input.

## Presentation components

```forth
s" Observatory session" .title
s" Connected equipment" .section
s" Important observing note" .emphasis
s" Long prose constrained to the presentation width." .wrap
s" Nested explanation" 2 .indent
s" Camera ready" .OK>
s" Refocus recommended" .W>
s" Capture preview" .bullet
s" Wheel at LUM" 1 .branch
s" Continue observing" .Q>
```

Panels group related fields:

```forth
s" Camera" panel{
s" Model"       s" ASI2600MM Pro" .field
s" Temperature" s" -10.2 C"       .field
}panel
```

Stable bars are useful for histograms and measured proportions:

```forth
54 100 36 .bar
```

`presentation.width` controls rules and panels. `field.width` controls the
label column used by `.field`.

## Streaming tables

Tables accept ordinary Forth output inside each cell. They use padding rather
than cursor positioning, so the same definition produces box drawing on a
terminal and a clean ASCII table when redirected.

```forth
0 14 1 table
row |h s" Filter" LJ. |h s" Exposure" LJ.
row |r |r
row |t s" LUM" LJ.    |t s" 60 s" RJ.
row |t s" RED" LJ.    |t s" 120 s" RJ.
row |f |f
}table
```

The arguments to `table` are left margin, cell width, and cell text margin.
Cell tags are:

| Tag | Purpose |
| --- | --- |
| `|h` | Heading or top-border cell |
| `|t` | Text cell |
| `|l` | Intermediate rule cell |
| `|r` | Heading ruler cell |
| `|f` | Footer cell |
| `|b` | Borderless cell |

`LJ.`, `CJ.`, and `RJ.` display strings left-, centre-, and right-justified.
Ordinary words such as `.`, `type`, and `."` may also be used directly.

`ForthVT100_tables_test1.f` demonstrates ForthBase ordered string maps:
`allocate-map` creates the data, and `s" RA" F1 map@ RJ.` renders a value
without adding dictionary words or changing the search order.

## Low-level VT100 vocabulary

`ForthVT100.f` retains direct controls including:

```forth
vt.bold       vt.faint      vt.underline
vt.red        vt.green      vt.cyan
vt.reset      vt.column     vt.move
vt.erase_line vt.cursor_off vt.cursor_on
```

These controls automatically become no-ops when stdout is redirected. Control
sequences preserve Forth's logical `out` column, allowing layout code to use
ordinary sequential output safely.

## Showcase

Run the astronomy-oriented presentation gallery from this repository:

```powershell
& 'E:\Coding\VFXForth\Bin\VFXterm.exe' `
  '.\examples\AstroImagingShowcase.f'
```

It demonstrates equipment panels, observing hierarchy, transient solving
status, progress, a filter plan, semantic messages, and a preview histogram.
It returns to the Forth prompt so the presentation remains visible. For a
bounded run which exits after the showcase, use:

```powershell
& 'E:\Coding\VFXForth\Bin\VFXterm.exe' `
  '.\examples\RunAstroImagingShowcase.f'
```

Redirecting either command produces the plain representation.

## Tests

Run the standalone test suite:

```powershell
.\tests\Test-Presentation.ps1
```

The tests verify:

- redirected output contains no ANSI escape characters;
- transient status does not leak into redirected output;
- errors and diagnostics retain textual severity;
- panels and tables retain their structure;
- forced terminal rendering emits ANSI control;
- redirected countdown does not consume command input.

The repository `startup.f` loads the shared Forth library registry so examples
and tests can run independently of AstroImagingInForth.
