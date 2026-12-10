# Architecture

## Tab names, directories and workspace reopening (0.4.0)

Tab labels use the local folder basename (or remote host) independently of
shell-supplied window titles. Custom names are trimmed and bounded. The native
tab tooltip retains the full path. Numbered shortcuts and Rename Tab use the
same configurable menu-binding system as other commands.

The local shell PID's `PROC_PIDVNODEPATHINFO` cwd is refreshed after PTY activity,
on focus and before creating/saving a tab. No shell hook or new idle timer is
needed. Remote OSC directory reports remain display metadata, never a local
directory for a new shell.

Optional workspace reopening stores one versioned, bounded UserDefaults value:
ordered window groups, ordered local folders/custom names, selected tabs and
the active group. Format version 2 adds each tab's split layout (`SavedPaneLayout`:
the pane tree with axes, divider ratios and a folder per leaf, plus the focused
pane's index); `SessionTab.directory` stays the focused pane's folder. Version 1
workspaces still load as single panes, and a missing or corrupt layout falls back
to one pane in `directory`. At most 16 panes per tab are restored. Confirmed quit saves it before shell shutdown removes windows;
Cancel leaves it alone. Empty workspaces clear the value, so manually closed
tabs are not resurrected. Disabling restoration or resetting settings clears it.
Launch restores fresh shells with explicit native tab grouping; missing folders
fall back to home. Each tab's split tree is rebuilt in the same step that creates
the tab (`TerminalWindow.restore(layout:focused:)`, reusing the normal pane
creation), the saved pane takes first responder without making the window key, and
divider ratios are applied again on the next run-loop turn once layout has settled. Existing last-window geometry is reused; commands, output,
remote connections and per-group geometry are not serialized.

Lean Term uses Swift and AppKit around SwiftTerm's existing local-process terminal
view. CoreGraphics/CoreText is explicitly selected. The app adds no renderer,
parser, PTY reader or input encoding layer. Appearance changes remain event-driven.

- `AppDelegate` owns menus, preferences, windows and aggregate quit coordination.
- `TerminalPane` owns one shell session: its SwiftTerm view, process lifecycle,
  activity tracking, working directory and per-session preferences and theme. It
  reports window-level effects (title, status, tab mark, closing) through
  `TerminalPaneHost`.
- `TerminalWindow` is the window controller of one native tab. It owns the window,
  footer, toolbar, tab mark and close confirmation, hosts a collection of panes
  (currently always one) and aggregates their state: the focused pane supplies
  title, subtitle and session mark, any pane can mark the tab busy or unseen.
  Native tabs group ordinary windows; each tab has an independent lifecycle.
- `SettingsWindow` applies small typed preferences to all sessions. macOS
  UserDefaults persists them under `com.mattivilola.leanterm` for this first version.
- `LeanTermCore` contains the testable preferences and login-shell launch values.

The last active terminal frame is saved on focus changes, the end of live resize,
close and quit. Relaunch fits that frame to an available screen, recovering a
disconnected display. Fullscreen transitions retain normal-window placement;
tab/session contents are not restored. `--reset-window` clears only saved window
geometry; `--reset-settings` also clears the app's visual preferences. Smoke mode
uses a separate preferences domain for both geometry and visual settings.

## Quick Terminal

A global shortcut (default ⌃⌥⌘T, `QuickTerminalHotKey` in Core: key code, modifiers, at least two modifiers) toggles one
dedicated `TerminalWindow` created with `Style.quickTerminal`. `GlobalHotKey` registers it with Carbon
`RegisterEventHotKey`, which needs no Accessibility permission. Carbon calls a non-capturing C callback on the main
thread; it only hops to the main actor and invokes a static `@MainActor` handler. Registration happens when
`quickTerminalEnabled` is on (never for isolated smoke or benchmark runs), is replaced when the shortcut changes,
steps aside while the Settings recorder (`HotKeyRecorderButton`) listens, and is removed on disable and quit. A failed
registration (combination taken) is kept as `quickTerminalHotKeyError` and shown beside the setting.

The window is a borderless `QuickTerminalPanel` (key-capable `NSPanel`, no toolbar or traffic lights), `tabbingMode =
.disallowed`, `level = .floating`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`, with the normal
footer and pane support plus a 1 pt phosphor border (35%) at its bottom edge and the window shadow. It is created on the
first toggle and its shells keep running while hidden. Pressing the shortcut shows it if hidden or not key and hides it
if it is key. It spans the screen under the mouse, 40% of the visible height, attached below the menu bar. Showing
slides it down in 180 ms, hiding slides it up in 140 ms before `orderOut` (`NSAnimationContext` frame animation, size
constant so the terminal never reflows); Reduce Motion fades instead. A generation counter makes superseded animation
completions do nothing. With `quickTerminalHidesOnDeactivate` it also hides when the app resigns active or another
window of the app becomes key (its own sheets, alerts and child palette are ignored, as is the activation that a show
itself causes).

It is excluded from workspace save/restore, quit-after-last-window, window placement saving, command palette tab
entries and as a New Tab target (a new tab joins the last ordinary window, though it still inherits the Quick
Terminal's folder while it is key). Quit confirmation counts its live shells like any session. When its last pane
closes, the window is released and the next toggle creates a fresh one.

## Input conveniences

Dropping files or text onto a terminal inserts shell-escaped paths (`ShellEscape`,
as Terminal.app does) or the text through SwiftTerm's `pasteText`, so bracketed
paste is honoured and no Enter is ever sent. Secure Keyboard Entry (App menu,
off by default) holds a Carbon secure-event-input request only while the app is
active, tracked by one Bool so enable/disable stay balanced and release on quit.

`LeanTerminalView` overrides SwiftTerm's `paste(_:)`, the single entry point for
⌘V and Edit › Paste. A multi-line clipboard sent to a program that has not enabled
bracketed paste first shows a sheet with a short preview; "Don't ask again" and
Settings › Terminal turn `confirmMultilinePaste` off. Other pastes are untouched.

## Redacted copy

Opt-in (`redactCopies`, off by default, Edit menu and Settings › Terminal) because it silently changes copied
text. `LeanTerminalView` overrides `copy(_:)`: with the preference on, the selection from SwiftTerm's
`getSelection()` goes through `SensitiveDataRedactor.redact` (Core, pure) in a detached task, and the result is
written to the general pasteboard as plain text back on the main actor; a copy requested while one is running is
ignored. Edit › Copy Without Sensitive Data (⌥⌘C, in the shortcut map) always redacts. When items were removed the
window footer shows "Copied · n sensitive items removed" for 3 s, then restores the previous status text unless
it changed meanwhile.

## Clickable paths

⌘-click opens paths in visible output. SwiftTerm reports the clicked cell and gives explicit OSC 8 links priority
over the displayed text. It validates those links and routes approved local file URLs to Lean Term's path actions.
For plain output, `ListingPathDetection` recognizes macOS `ls` and eza long rows and eza's short columns. It uses
the listing command from a bounded range of surrounding rows to find the listed directory. Relative listings use
the live shell directory when only listing rows remain before the current prompt.

`PathDetection` handles other text and source locations such as `:line:col`, `(line,col)` and Python's `, line N`.
`FileOpener` expands `~`, checks that the path exists and can try the path without a Git `a/` or `b/` prefix.
Output is inspected only on ⌘-click or ⌘-hover. The release reaches SwiftTerm without ⌘ for paths that Lean Term
handles, so its implicit link handling stays out. Lean Term's local path actions are excluded in remote sessions.

An existing path under a ⌘-held pointer also gets a phosphor highlight: `PathDetection.match` returns the token's
character range and `column(ofCharacterOffset:)` maps it back to terminal columns, so `PathHighlightView` (one
lazily created, mouse-transparent, never-drawing layer view above the terminal) covers exactly the token's cells on
the hovered row. Fade, underline growth, slide to the next token and the delayed action hint are Core Animation
transactions plus one cancellable work item; Reduce Motion keeps only fades. The highlight fades out when ⌘ is
released, the pointer leaves, on click, scroll, losing key status or the pane's coalesced output notification.

Files open with Settings › Terminal › "Open files with": Lean VS Code (default, `lean-code://file<path>:<line>:<col>`;
falls back to the default app when not installed), the default app, or a chosen app, stored as
`Preferences.fileOpener`. A folder types `cd -- <escaped path>` when a local shell is at its prompt and otherwise,
or with ⌘⇧, opens a new tab there.

## Find

Find (⌘F, toolbar button, Edit › Find) opens a compact bar at the top of the focused pane, inside the pane view so
the terminal moves down instead of being covered (`FindBarView`; Esc or Done closes it and returns focus to the
terminal). `LeanTerminalView` overrides SwiftTerm's `performFindPanelAction` / `performTextFinderAction`, so every
existing menu item, shortcut and toolbar action (Find, Find Next ⌘G, Find Previous ⇧⌘G, use selection) reaches the
pane's `FindController`; SwiftTerm's own bar and `findNext` stay untouched (the smoke check still uses
`findNext`). The editable field editor forwards the same actions, so ⌘G works while the field has focus. ⌘F
focuses the field and selects its existing text. "Aa" (match case)
and ".*" (regular expression) persist as `findMatchCase` / `findUseRegex`; a change in one pane updates all panes
through `Preferences`. Each pane keeps its own query when its bar closes.

`TerminalSearch` (Core, pure) searches an array of row strings, literally or with `NSRegularExpression`, and returns
matches as row, start column, end row and end column (wide characters count two columns, via the same helpers as
path detection). Soft-wrapped lines (`isWrapped` from the content snapshot) are joined so a match can continue on the
next row; rows that wrap are padded to the column count first because their trailing blanks are trimmed. Matches
are capped at 10,000 ("10,000+"); an empty query or a zero-length regex match finds nothing; a bad pattern reports
"Invalid pattern".

Cost model: nothing runs while the bar is closed. Typing waits 120 ms (one `DispatchWorkItem`), then the search
copies the buffer text with SwiftTerm's public `terminalContentSnapshot(region: .rows)` in chunks of 1,000 rows on a
background task (a few milliseconds of terminal lock per chunk, so output and drawing are never stalled; about 0.5 s
for 100,000 lines) and searches it there (about 30 ms literal, 130 ms regex over 100,000 lines). Rows are kept as
scroll-invariant numbers, so results stay correct while old scrollback is trimmed. The full-screen (alternate)
buffer is searched while it is showing. New PTY output re-runs the search coalesced into one work item, at most
four times a second and never more often than ten times the last search took; hidden panes do not search.

Presentation: `FindHighlightView` is a hit-test-transparent, never-drawing layer view above the terminal (like
`PathHighlightView`). Visible matches (found with a binary search over the sorted list) get a translucent phosphor
tint across the row and stronger rounded rectangles over the matching cells. The current row and match use amber,
with a border around the matching cells. Highlights are recomputed on scroll, layout and
new results. Choosing the current match selects it (`selectBufferCells(from:to:)`, so ⌘C copies it) and centres it
when it is not on screen. `selectBufferCells` is the one SwiftTerm API that was missing, added to the existing
"prompts" patch in `script/prepare_dependency.py` (selecting an exact cell range of the buffer needs the internal
selection service).

## macOS integration

Open requests (`application(_:open:)`) turn folders into a tab at that folder, `.command`/`.tool`
scripts into a tab at their folder that types the escaped path plus `; exit` once the shell starts,
and `ssh://` links into a tab that types `ssh [-p port] [user@]host`. Links are parsed by the strict
`SSHLink` in Core; unvalidated text never reaches a command line. Opens delivered before launch
finishes are queued: a saved workspace is restored first and the opens join its active window; otherwise they replace the default window. The Info.plist (from
`script/package_app.py`) declares folder and shell-script document types at Alternate rank, the `ssh`
scheme, and two Finder services served by `ServicesProvider`. Lean Term never claims defaults itself;
the Settings button is the only place that requests them.

## Shells and shutdown

The account's login shell starts at home, or an explicitly supplied directory,
with its ordinary startup files. Account identity and terminal capabilities are
set explicitly; inherited PATH and locale are preserved. OSC 7 updates are used
only for existing local directories. No shell hooks are installed or commands
replayed. New sessions inherit the known directory, which may remain home if the
shell does not report directory changes.

Closing a live session asks for confirmation. The app sends HUP, keeps the view
alive, and uses one cancellable KILL fallback after 750 ms. SwiftTerm owns the
race-safe child signal, reap and output drain. App quit waits asynchronously for
all owned sessions; ordinary shell exit retains final output in its window.
Normal shell/PTY hangup semantics apply to descendants. This is not a process-tree
manager and does not promise to stop deliberately detached jobs.

## Prompt navigation

Opt-in and shell-driven: Lean Term never injects hooks. When the shell emits OSC 133
(`docs/SHELL_INTEGRATION.md`), SwiftTerm stores zero-width prompt marks on buffer lines and tags
cells written after `C` as output. Terminal › Previous/Next Prompt (⌘↑/⌘↓) use SwiftTerm's public
`previousSemanticPromptRow()`/`nextSemanticPromptRow()` and `scrollTo(row:)`; past the last prompt the
view returns to the live bottom. Edit › Select Command Output (⇧⌘A) asks the view for the commands
(`semanticCommandSpans(rows:)`, below) around the viewport top, or the newest ones at the live bottom,
and `CommandOutputLocator` (Core, pure) orders them; the first with output cells
(`semanticOutputRows`) is selected with `selectBufferRows`. Scans run only when a command is invoked or
a menu is validated (`hasSemanticPrompts`, early exit), never per frame or on output. The items are
disabled without prompt marks and in the alternate screen. Those row-level helpers are the only public
API SwiftTerm lacked, so `script/prepare_dependency.py` adds them to `MacTerminalView.swift` under the
same exact-hash rules as the lifecycle patch.

## Command status

Margin bars, scanner pulses and the red finished ring show how commands ended. They need the shell to
send `OSC 133;D;<status>` (`docs/SHELL_INTEGRATION.md`) and cost nothing before the first OSC 133 mark.

Data flow:

1. SwiftTerm's `D` handler (patched) parses the first positional field after `D` as a decimal status and
   stores it on the buffer line that opened the active prompt, i.e. the command it ends. It is a plain
   optional on `BufferLine`, next to the marks, so it follows the line through scrollback trimming and
   reflow and is dropped when the line is recycled. A `D` before any prompt, or without a number, is ignored.
2. `semanticCommandSpans(rows:)` returns `SemanticCommandSpan(promptRow, lastRow, exitCode)` for the
   commands intersecting the given buffer rows: it scans upward from the first row to the enclosing
   prompt, then forward over the range. A command ends on the row before the next prompt (at the cursor
   while none follows). `exitCode` is nil while the command runs, when none was reported, or when the
   command is longer than the scan limit. Every scan is bounded by `semanticScanLimit` (10,000 rows)
   beyond the requested rows, so 100,000 lines of scrollback cost the same as 10,000.
3. `TerminalPane` observes OSC events (`observeOscEvents`, SwiftTerm's private serial queue). The handler
   keeps only OSC 133 sequences, parses them (`ShellMark`, Core) and hops to the main thread with a
   monotonic timestamp: `C` starts the clock, `D` gives duration and status.
4. `CommandStatusLayout` (Core, pure) turns spans into viewport-clipped bars for finished commands.
   A silent success (status 0 and no output cell, such as an empty Enter or `cd`) gets no bar; a failure
   always does. Spans therefore carry `hasOutput`, computed only for status 0 with an early exit.
   `CommandStatusView` draws them as reused `CALayer`s in the pane's left padding (3 pt wide, 5 pt from the
   edge); only the bars hit-test, for a tooltip (`CommandOutcome.summary`) and a click that selects the
   command's output rows.

Cost bounds: the view has no `draw(_:)`. Refreshes are triggered by output, scrolling
(`scrolled(source:position:)`), resize, theme and visibility changes and OSC 133 marks. They are coalesced
into one pending `DispatchWorkItem` with a minimum spacing of 125 ms (at most 8 per second) and no
repeating timer, and they are skipped while the pane is not visible, the preference is off or no OSC 133
mark has been seen. An unchanged result touches no layers. Only the newest bar fades in (150 ms).

Colours: exit 0 is the theme phosphor at 75 %; a non-zero status is `TerminalTheme.failure` (dark
`#ff6b6b`, light `#c62828`); 128 and above (a signal) is the theme amber. Running or unknown commands get no
bar.

Other signals use the same data. A failing command in the viewed pane pulses the scanner line once red
(a successful one only if it ran 10 s or more; Ctrl-C style interruptions stay quiet) with a render-server
animation of about 600 ms, or a 400 ms static tint under Reduce Motion or Low Power Mode. A tab whose
unseen finished command failed shows the finished ring in red, and the background notification reads
"Failed (exit N) after …" when the status arrived within 2 s of the job's end. Pulse and ring follow
Settings › Activity › Show command status in the margin; the notification wording does not.

## Pinned compatibility patch

SwiftTerm is pinned to `309adcc28bdf0e01f6403d04616323b379fb5635`. Its public
`terminate()` supports TERM only, while its private reaper already protects signals
against PID reuse. `script/prepare_dependency.py` makes three small lifecycle changes:

1. Expose `terminate(signal: Int32 = SIGTERM)`.
2. Permit a later signal while the session is already terminating.
3. Forward the requested signal to that existing safe reaper.

The OSC 133 extension touches three more files: `Terminal.swift` (the `D` handler stores the status),
`BufferLine.swift` (the optional `semanticExitCode`, copied, moved with full-width copies and cleared next
to the continuation epoch) and `MacTerminalView.swift` (`hasSemanticPrompts`, `semanticViewport`,
`semanticCommandSpans(rows:)`, `semanticOutputRows(promptRow:lastRow:)`, `selectBufferRows(_:)`).

The footer reads the normal buffer's retained history and capacity together under the terminal lock, even
while an alternate screen is active. Clearing history with ED 3 or a full reset now posts the same
coalesced scroll notification as ordinary output. The footer also refreshes on resize and pane focus changes.

Each patch is an exact-anchor replacement checked against the reviewed original and patched SHA-256; a file
holding an earlier reviewed patched version is restored from the checkout's git `HEAD` and patched again.

The renderer and I/O pipeline are unchanged. The script verifies the
revision and exact original or patched source SHA-256, refuses any other contents,
and changes only the task-owned SwiftPM checkout. Synchronous main-actor startup
finishes before the app requests shutdown; concurrent startup/shutdown would need
an additional upstream pending-signal change. Keep this patch small and review it
when updating the dependency. Upstream's license is retained in
[third-party notices](../THIRD_PARTY_NOTICES.md).

## Fonts, cursor and line spacing

The Font setting offers SF Mono plus every installed fixed-pitch family, read from `NSFontManager` the first time Settings opens; a saved font that is no longer installed is shown as missing and renders in SF Mono. Line spacing is applied through SwiftTerm's `lineSpacing`, so `cellMetrics()` and pane minimum sizes keep deriving cell height from `getOptimalFrameSize()`; the blinking cursor variants fall back to steady while Reduce Motion is on.

## Scope

This first usable v1 includes local shells, native windows/tabs, Find, configurable
scrollback, copy/paste, font/palette/cursor settings and System/Light/Dark following.
Splits, editable TOML configuration, hot reload, metrics,
restoration and startup commands remain roadmap items. No telemetry, AI service,
web runtime or plugin system is added.

## Shortcuts and updates

A typed shortcut map drives the menus and the reference/editor window. The
recorder consumes key events only while active, checks existing bindings through
an inert native menu, and saves overrides in UserDefaults. Fixed native editing
and alternate tab shortcuts remain available.

Sparkle 2.10.1 owns release update scheduling, signed-feed/archive verification,
downloading and installation. Development and smoke builds do not start it.
Sparkle's quit request passes through the same asynchronous session confirmation
and cleanup path as ordinary quit. Private signing keys stay in Keychain; release
scripts publish only verified, signed and notarized artifacts.

## Resource footer and session exit preferences (0.1.3)

One shared sampler reads the process tree off the main thread once per second
while the app is active and a terminal is visible, and every five seconds while
inactive but visible. It stops when disabled, all terminals are hidden, or quit
is pending. Each pane shows usage for its local shell and descendants, alongside
totals for the GUI process and its descendants. CPU compares Mach tick counters
between readings of the same process identity. Memory sums the sampled process
footprints. Footer sparklines track the totals and are layer-backed views with
`CAShapeLayer`s (60-sample history, zero-based scales, gaps across pauses) that
rebuild only their paths on new values, and labels are assigned only when their
text changes. Narrow windows hide the sparklines to make room for the readings.

Close-on-shell-exit and quit-after-last-session are independent opt-in settings;
missing values retain the existing keep-open behavior. Launch failures remain
visible. Sessions are registered before starting the shell. Natural exit closes
a configured tab only after reap/output drain, while an outstanding confirmation
sheet keeps its window. Cancel retains output from a shell that finished during
the quit prompt. Last-session quit is queued once, rechecks for newly opened
sessions, and uses normal NSApplication termination so updater behavior is kept.

Scrollback is the `scrollbackLines` preference (1,000 to 100,000 lines, default 10,000; Settings › Terminal).
New panes start with it and changes reach open panes through SwiftTerm's public `changeScrollback`;
shrinking trims the oldest lines.

Cmd-K feeds local erase-display/cursor-home operations and discards normal
scrollback through SwiftTerm’s supported APIs. It never sends a key or command
to the child process, never resets terminal modes, and clears stale selection.

## Activity scanner and tab marks

A foreground job is running when `tcgetpgrp` on the PTY returns a process group
other than the shell’s. Alternate-screen programs (vim, htop) show nothing. SwiftTerm’s
supported output hook, which runs on the parse thread, only bumps an atomic counter and
arms a flag; the first output after each sample hops once to the main thread to wake the
monitor. A pure model (`SessionActivityModel`) turns samples into idle, sweeping (output
within 5 s, after a 0.4 s reveal delay) or holding, and reports a long command (10 s or
more) that finished.

The monitor’s 0.5 s timer exists only while a job is running or output just changed, so an
all-idle app has no activity timer and no wakeups. The scanner is a 2 pt layer in the
padding above the terminal, never over it. Its sweep is one Core Animation animation
capped at 30 fps and rendered by the render server, so there is no per-frame main-thread
work. It is removed for hidden windows, and replaced by a static line under Reduce Motion
or Low Power Mode. The tab accessory shows a filled dot while busy and a ring when a long
command finished in a window you were not looking at, cleared when that window becomes key.
Both use the brand phosphor colour from the icon, whatever the palette. Each sample re-adds a
sweep that Core Animation dropped, so a tab that is selected again resumes animating.

Remote and root sessions are classified once per foreground job, not per tick: when the
foreground group changes, `ForegroundProcessReader` reads the leader’s name, effective uid
and (only for remote tools) argv through `sysctl`. `ssh`, `autossh`, `mosh-client` and `et`
make the session remote, and the ssh destination is parsed from argv for the tab tooltip and
subtitle. A remote session shows an amber `network` symbol and no busy dot or sweep, and polls
only while output changes, so typing over ssh does not animate; a root leader shows `number`
beside the normal dot. The remote working directory comes from OSC 7 with a non-local host and
only feeds the subtitle; it never changes the local directory or the represented URL. Limitation:
ssh started inside a local tmux or screen is not visible, since the foreground job is the multiplexer.

OSC 9;4 progress reports use SwiftTerm's own 3 pt bar at the top of the terminal; Lean Term
only tints it with the brand phosphor colour. SwiftTerm keeps the error and paused colours.

The bell is observed through SwiftTerm’s open `bell` hook (`LeanTerminalView`), coalesced to
one main-thread hop per burst. It stays silent and only puts an amber bell in the tab of a
session that is not being viewed, cleared when its window becomes key.

Notifications are opt-in (`notifyInBackground`, off by default). The permission is requested
only when the preference is turned on, and nothing touches the notification centre while it
is off or in smoke mode. A long command that finishes in a tab you are not viewing posts one
notification, replaced per tab and cleared when the tab is viewed or closed; clicking it
brings that tab forward. The Dock badge counts tabs with an unseen finished command or bell.

Host colour rules are stored as JSON in UserDefaults, none by default. Each is matched with
`fnmatch` (case-insensitive) against the remote host, OSC 7 host first, and colours the tab
symbol and draws a steady scanner line while the session is remote.

## Launch path

Sparkle's updater controller is created at launch so the menu item and settings exist, but the updater starts (and its first background check runs) once, five seconds after launch, or earlier if Check for Updates is chosen. Workspace restore opens every saved window with its selected tab immediately and adds the remaining tabs one per run-loop turn at their saved positions, starting each shell as its tab is created.

## Split panes

A tab (`TerminalWindow`) arranges its `TerminalPane`s with `PaneLayout`
(`LeanTermCore`), a pure, Codable binary tree: leaves are pane ids, splits have an
axis (`horizontal` = side by side, `vertical` = stacked), a divider ratio and two
children. Splitting, removing (the sibling takes the parent's place), neighbour
lookup by geometry in a unit square, equalising and ratio updates are value
operations on that tree.

The window renders the tree as nested thin `NSSplitView`s (`PaneSplitView`) whose
leaves are the panes' own views. A structural change rebuilds only the split views
and reparents the existing pane views; panes and their shells are never recreated.
Divider drags write their ratio back into the layout through
`NSSplitViewDelegate`, and the delegate keeps every pane at least about 20 columns
by 4 rows. The footer stays one per window and shows the focused pane's status and
size; title, subtitle, tab label and session mark follow the focused pane, while
the tab's busy, unseen and bell marks aggregate all panes.

The focused pane follows the window's first responder (observed once per window).
Inactive panes are drawn at 0.8 alpha when `dimInactivePanes` is on and the tab has
more than one visible pane. Zoom shows only the focused pane's view in the pane area
(the others keep running, detached from the view tree) and ends on split, close,
pane selection or a second toggle. Split Right and Split Down start the new shell in
the focused pane's current folder.

File › Close closes the focused pane when a tab has several (with a confirmation if
its shell is live) and otherwise the tab as before; the window's close button always
closes the whole tab. A pane whose shell exits closes itself under the close-on-exit
preference, and the last pane closes the tab. Workspace saving records each tab's
layout (shape, axes, ratios, every pane's folder, focused pane) so reopening on
launch restores the splits with fresh shells; zoom is not persisted.

Panes can be rearranged within a tab. `PaneLayout.moving(_:to:edge:)` takes a pane out and
splits the target on one side (ratio 0.5); `swapping(_:_:)` exchanges two leaves and keeps
the shape. Terminal › Move Pane Left/Right/Up/Down (⌃⌥⌘ arrows, in the "new actions" set of
the shortcut map) swap the focused pane with its geometric neighbour. For the mouse,
`PaneGripView` covers the 12 pt top padding of each pane: after a 150 ms hover it fades in
a small grip (only with several panes and no zoom). Dragging the grip is plain
`mouseDown`/`mouseDragged`/`mouseUp` on that view, forwarded to `PaneDragController`, which
dims the source pane to 0.6, finds the pane under the pointer in the pane area and shows a
phosphor `DropIndicatorView`: the nearest half of the target, or the whole target (swap) in
its central 30%. The overlay animates its frame for 100 ms unless Reduce Motion is on.
Dropping applies `moving` or `swapping` and rebuilds the split views around the existing
pane views (no pane or shell is recreated); Esc, a drop outside any other pane, or any
layout rebuild cancels. Drags stay inside one tab. The controller holds an Esc key monitor
and disabled cursor rects only while a drag is running.

## Command palette

Terminal › Command Palette… (⇧⌘P, in the shortcut map) opens `CommandPalette`, a borderless
`NSPanel` (menu-material `NSVisualEffectView`) attached as a child window near the top of the key
terminal window. It is built on open and released on close, so nothing runs while it is closed.
Entries are gathered at open time: every enabled, actionable item of `NSApp.mainMenu` (menus are
`update()`d first so validation applies; separators, hidden items, submenu parents, Services, Open Recent,
window-list items, Quit and the palette itself are skipped), plus a "Go to Tab: <label>" entry for each tab
of every terminal window. Running an entry closes the palette, makes the terminal window key again, then
invokes `NSApp.sendAction(item.action, to: item.target, from: item)` so first-responder actions reach the
focused pane. `CommandMatcher.score` (Core) is a case-insensitive subsequence match with bonuses for word
starts and consecutive characters; an empty query lists the last 8 run titles (memory only) and then menu order.

