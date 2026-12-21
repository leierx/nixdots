# Hacking on the shell

Code conventions, architecture, gotchas and testing for `hyprland/quickshell/`.
Visual tokens, widget anatomy and surface specs live in [`STYLE.md`](./STYLE.md);
NixOS/Home Manager module wiring lives in [`AGENTS.md`](../../../../AGENTS.md).

## Runtime overview

[Quickshell](https://quickshell.org) 0.3.2 with patches in `../patches/`
(see `TODO.md` `## Upstream`: `quickshell-image-data.patch`,
`quickshell-crash-relaunch.patch`, `quickshell-service-restart.patch`,
`quickshell-bluez-agent.patch`, `quickshell-fileview-commit.patch`,
`quickshell-colorquant-cancel.patch`, `quickshell-sni-optional-props.patch`,
`quickshell-process-timeout.patch`, `quickshell-monitor-refresh.patch`).

- **`quickshell.service`**: restarts on `X-Restart-Triggers`, 1 s after a crash,
  `StartLimitIntervalSec=0`, `MemoryMax=2G` (`MemorySwapMax=0`),
  `QS_PIPEWIRE_IMMEDIATE_RECONNECT=1`, `QT_SCALE_FACTOR` from `quickshell.scale`.
  Quickshell's crash guard also re-execs in place under the same pid (logging
  the core-dump child's pid).
- **`shell.qml`**: runs `qs list -p` first and quits if an older instance of this
  config is already running on the display; otherwise instantiates `bar/`,
  `center/`, `controls/`, `launcher/`, `notifications/`, `osd/`, `power/`,
  `shortcuts/`, `tooltip/`, `weather/`, `idle/`.
- **Nix inputs (`nix/` in the built store dir)**:
  - `Colors`: palette colours as Qt `#aarrggbb`.
  - `Hyprsplit.workspaces`: workspaces per monitor.
  - `Symbols`: MDI 7.4 SVG path strings generated from `../scripts/symbols.tsv`.
  - External tools run by name from `PATH`; `../quickshell.nix` installs what
    other features do not.

## Shared primitives (`common/`)

### Windows, panels and focus

| Type | Role |
| --- | --- |
| `Screens` | Filters out Hyprland's headless `FALLBACK` output (`Screens.real`); resolves `Screens.focused` to `real[0]` while a removed monitor's focus event is still in flight |
| `Panels` | Single active panel name (`open`, `close`, `toggle`, IPC `panels`). Global: `apps`, `clipboard`, `monitors`, `windows`, `nixpkgs`, `shortcuts`, `power`, `gallery` (qs-test). Per-screen: `center:DP-1`, `controls:DP-1`, `tray-menu:DP-1` (bare `center`/`controls` resolve to `Screens.focused`; `tray-menu` opens only from a tray press). Refuses to open when `Screens.real` is empty; closes when its screen leaves `Screens.real` |
| `Overlay` | Full-screen layer on `WlrLayer.Overlay`. Takes `Exclusive` keyboard focus only until focused, then drops to `OnDemand` so clicking a window on another monitor transfers focus and closes the panel. Dims the screen at 60 % (`Theme.modalDim`) behind `card` |
| `Popover` | Extends `Overlay` with `shown` fade (`popupTime`), `hidden` signal for `LazyLoader` teardown, and 35 % dim below the bar (`Theme.popoverDim`), or 88 % full-screen dim (`Theme.backdrop`) when `backdrop: true` |
| `ClickAway` | Full-screen `WlrLayer.Bottom` surface on every screen, masked (`Region {}`) unless a panel is open, so clicking bare desktop closes the active panel while window clicks pass through |
| `Card` | Floating surface (`popoverBg`, 1 px `popoverBorder`, base `Shadow`). `popup: true` (banners, tray menus over the undimmed desktop) uses `popupBorder` + `spreadBy: 4`; `osd: true` uses `osdBg`/`osdBorder`, pill radius, no shadow. Handles `Escape` (calling `back()` first if set), restores focus if a focused child is destroyed, scrolls nested `Flickable`s to keep the keyboard's item in view, and steps `Tab`/arrow focus through `ListView` delegates by index (creating off-screen rows) |

### Processes, state and input helpers

| Type | Role |
| --- | --- |
| `Command` | `Process` with a `timeout` (default 10 s; 5 s shortcuts, 30 s curl, 120 s clipboard cache). Sends a critical notification on failure (or `console.warn` when `quiet: true`), escaping markup and trimming stderr to 1000 chars, and closes the panel that was open when it started |
| `Watcher` | Long-lived line-streaming `Process` wrapped in `env --default-signal=PIPE` (Quickshell children inherit SIGPIPE ignored) with exponential backoff (5 s to 300 s, reset after 60 s uptime) |
| `Detached` | Launches apps in `systemd-run --user --scope` with `QT_SCALE_FACTOR` cleared; sends a critical notification if the binary is missing from `PATH` |
| `StateFile` | `FileView` in `Quickshell.statePath(name)` that defers `writeAdapter()` via `Qt.callLater` and queues writes until the initial async load completes (`ready`) |
| `Time` | 1 s `Timer` aligned just past each second, updating `Time.now` on minute boundaries (`SystemClock` spins at 1 ms across repeated DST hours) |
| `WheelSteps` | `WheelHandler` accepting both `Mouse` and `TouchPad`, accumulating partial touchpad deltas into 120-unit notches (`stepped(int steps)`) and resetting on direction change |
| `keep.js` | Preserves object references by key across array rebuilds so `ScriptModel` does not mis-diff unchanged rows |

## QML conventions

### Structure and state

- **Comments**: none by default, no headers, one line *why*, never *what*.
  Component summaries belong here and in `STYLE.md`, not in QML.
- **Tokens**: colours, fonts, radii, shared sizes and durations come from
  `Theme`. A dimension owned by one component stays in that component.
- **Sharing**: move a piece to `common/` at ~3 uses; keep a single-file widget
  as an inline `component` unless the file is doing several unrelated jobs.
  Inline component names must be unique across the shell and never shadow
  `common/` (enforced by `qs-design-lint`, except `Preview` in launcher modes).
- **Scoping in inline components and delegates**: QML resolves top-level file
  `id`s before an inline component's or delegate's own properties. Always
  qualify own properties through the component's own `id` (`list.results`,
  `row.heading`).
- **Declarative flow**: bindings over imperative code; signal handlers only
  react. Create transient windows as they open (`LazyLoader`, `Variants` keyed
  by what they show) so every open starts from clean state.
- **Panels and persistence**: open and close panels exclusively through `Panels`;
  persist state exclusively through `StateFile`.

### Input, cursors and hover

- **Every `MouseArea` names `cursorShape`** (enforced by `qs-design-lint`):
  - `Qt.PointingHandCursor` where a click performs an action.
  - `Qt.ArrowCursor` where a click does nothing, only dismisses, or on tray
    icons (few act on left-click).
  - `Qt.ClosedHandCursor` while dragging.
  - `undefined` on a wheel-only `MouseArea` laid over other controls or beside a
    parent's `HoverHandler`, because Qt takes the topmost item's cursor.
  - Under a disabled ancestor a `MouseArea`'s `enabled` still reads `true`: bind
    `enabled: root.enabled` and set `cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor`.
  - Debug cursor winners with `qt.quick.hover.cursor` logging or `qst cursors`.
- **Single-leaf hover rule**: Qt 6 hovers one leaf item and its ancestors, never
  siblings beneath it. Moreover, a press marks a `MouseArea` hovered outside
  that tracking, so nothing clears it if a sibling above takes hover. Never lay
  a hover-taking item over a `MouseArea` whose `containsMouse` you read;
  `TooltipArea` parents its `HoverHandler` onto its owner for this reason.
- **Keyboard activation**: guard `Keys.onReturnPressed` and `Keys.onSpacePressed`
  with `if (!event.isAutoRepeat)` so holding a key does not repeatedly fire or
  toggle the control.

### Untrusted data and process safety

- **`textFormat: Text.PlainText`**: required on every `Text` bound to external
  strings (app names, window titles, device/network names, notifications,
  tooltips), enforced by `qs-design-lint`. Qt's default `AutoText` parses HTML
  and can fetch remote `<img>` URLs or break layout.
- **Client file paths**: Qt opens local `Image` files on the GUI thread (or the
  single pixmap reader thread when `asynchronous: true`), and `ColorQuantizer`
  holds a shared thread-pool worker until EOF. Never pass a client-supplied path
  (which could be a FIFO or hung mount) directly to `Image` or `ColorQuantizer`;
  copy regular files into cache first with a timeout. Reject theme icon names
  containing `/`.
- **Client string keys**: V4 throws on `obj["__proto__"] = x`, and `constructor`
  / `toString` collide with `Object.prototype`. Use a `Map` (or
  `Object.create(null)`) for anything keyed by external strings.
- **Process timeouts**: use `Command`, `Watcher`, or an explicit `timeout`
  in milliseconds (`qs-design-lint` exempts `portalNote`). Each start resets
  the timeout; nonpositive values disable it. On expiry `Process` emits
  `timedOut`, sends SIGTERM, then SIGKILL after `killGrace` (default 2000 ms;
  nonpositive sends SIGKILL immediately).

## Gotchas by subsystem

### Qt and QML engine

- **Missing ES2019+ methods**: V4 lacks `Array.prototype.flatMap`, `flat`, and
  `Object.fromEntries` (enforced by `qs-design-lint`). Use `.map()` + spread.
- **`Timer` at `interval: 0` never fires**: use `interval: 1` for next-turn
  execution.
- **`ScriptModel` diffing (`keep.js`)**: `ScriptModel` with `objectProp` keeps
  delegates whose key survives a rebuild, but mis-diffs when rebuilt rows are
  new object instances (`TODO.md`). Pass rebuilt arrays through `common/keep.js`
  so unchanged keys keep their object reference.
- **`Instantiator` over a plain array**: rebuilds every delegate on any array
  change (killing child processes and resetting watchers). Wrap the array in a
  `ScriptModel`.
- **Lazy `Singleton` creation**: a `Singleton` is not instantiated until first
  referenced. An unread singleton's `IpcHandler` or `GlobalShortcut` does not
  exist (`qs ipc` prints `"Target not found."` and exits 0); touch it in
  `Component.onCompleted` of an active scope (`Bar.qml`, `Center.qml`,
  `Notifications.qml`).
- **`Binding` with `when: !area.pressed`**: leaks the bound value mid-drag.
  Capture held state imperatively in `onPressed` (`Slider.heldMaximum`).
- **`Behavior` with dynamic duration**: a `Behavior` whose `duration` depends on
  the same flag that drives the animated property can start with the previous
  duration. Use explicit `NumberAnimation`s started from the flag's change
  handler (`Popover.qml`, `ControlsPanel.qml`).
- **Binding order on state flips**: property values read at the instant a state
  flips depend on QML binding evaluation order; derive transition values from
  properties that stay put.
- **`Row` implicit width cycle**: sizing an item from a child `Row`'s
  `implicitWidth` while a child inside the `Row` clamps its `width` to the
  outer item's width silently settles at 0. Compute width from the children's
  `implicitWidth`s (`Button.contentWidth`).
- **`visible` under a hidden ancestor**: `visible` reads `false` whenever any
  ancestor is hidden. Test the condition that makes the item visible
  (`text !== ""`), not `visible`.
- **Point-sized fonts**: `Theme` fonts use `pointSize`, so `font.pixelSize` is
  `-1`. Measure line heights with `FontMetrics.height`.
- **`qmllint` quirks**:
  - Rejects `Edges.Bottom` assigned to an `Edges` property (wrap in
    `// qmllint disable incompatible-type`).
  - Rejects `PanelWindow.margins` (size the window instead).
  - Types `QsWindow.window` as `QObject` (use `Window.height` attached property).

### Rendering, images and animation

- **`RectangularShadow` memory leak**: Qt 6.11/6.12 leaks an internal
  `ShaderEffect` per destroyed `RectangularShadow` (`TODO.md`). `Shadow.qml`
  drives Qt's `qrc:/data/shaders/rectangularshadow.*.qsb` directly; it imports
  `QtQuick.Effects` itself because that plugin registers the `qrc:` resource.
- **`grabToImage` crash on destruction**: destroying an `Item` while its
  `grabToImage` request is pending crashes Qt's render thread
  (`QQuickItemGrabResult::render`). Keep `PictureCopies` items alive until the
  grab callback returns.
- **Negative window sizes in `ScreencopyView`**: with dozens of tiled windows on
  one workspace, Hyprland can tile some to negative dimensions; capturing one
  kills the shell (`wl_shm_pool` `"Invalid stride"`). Gate `ScreencopyView` on
  positive `[width, height]` from Hyprland IPC (`WindowsMode.qml`).
- **`ColorQuantizer` quirks**: reads only local files (`QUrl::toLocalFile`), and
  setting `source: ""` retains the previous image's colours. `Media.qml`
  downloads remote art first and accepts colours only when `source` matches the
  current local file.
- **Pixmap cache key**: Qt keys cached pixmaps by URL, `sourceSize`, `fillMode`,
  and window device pixel ratio. A hidden `Image` warming another's texture
  must match all four (`MediaCard.qml`'s `coming` and `cover`).
- **`Layout.alignment` snaps**: switching `Layout.alignment` cannot be animated;
  bind `Layout.topMargin` to a property with a `Behavior` instead
  (`NotificationGroup.qml`).
- **`ListView` `displaced` transition with growing delegates**: a delegate
  moving under `displaced` keeps its initial target `y` if a delegate above it
  changes height mid-animation. Lists with expandable rows (`controls/Menu.qml`)
  omit `displaced` and animate row `natural * grown` height directly.

### Wayland, Hyprland and layer shell

- **`PopupWindow` offset under `QT_SCALE_FACTOR`**: `PopupWindow` is offset by
  `monitor.x * (QT_SCALE_FACTOR - 1)` on any monitor not at `x = 0`. Every
  floating surface (popovers, tray menus, tooltips, OSD) is a `PanelWindow` /
  `Overlay` layer surface positioned in its screen's coordinates.
- **Dangling `ShellScreen` on unplug**: `window.screen` dangles while its
  monitor is being removed (`"dangling screen object"`). Capture
  `screen?.name ?? ""` once in `Component.onCompleted`.
- **`follow_mouse = 1` steals `OnDemand` keyboard focus**: under Hyprland's
  `mouseMoveUnified`, merely crossing a window with the pointer transfers
  keyboard focus away from an `OnDemand` layer. A layer that must tolerate
  pointer overshoot (`TrayMenu`'s slack region) includes that slack in its
  input ` mask`; only `Exclusive` holds focus against clicks too.
- **`hl.dsp.global` fires again on release**: a Hyprland bind dispatching
  `hl.dsp.global` runs on both press and release alongside anything else in the
  bind; give each global shortcut its own dedicated bind (`globalBind` in
  `../quickshell.nix`).
- **Caps Lock state lag**: Hyprland emits no lock-key event, and
  `input.keyboard.key` fires *before* the keyboard's lock state updates.
  `CapsLock.qml` polls `hyprctl devices -j` on keycode 66 at 0 ms and 150 ms.
- **`screencast` event noise**: Hyprland's `screencast` event fires for every
  frame capture (`grim`, window previews) and ends 500 ms after the last frame,
  so it cannot distinguish screen sharing from screenshots.

### Quickshell services and system daemons

- **`Process` signal order**: Quickshell emits `exited` *before*
  `runningChanged`. Starting a `Process` again inside `onExited` leaves
  `running` reading `true` throughout, so a binding on `running` never sees the
  first run end (`Brightness.qml` re-triggers via `Qt.callLater`).
- **`JsonAdapter` in `Component.onCompleted`**: mutating a `JsonAdapter`
  property inside its singleton's `Component.onCompleted` does not fire
  `onAdapterUpdated`. Wait for `StateFile.onReadyChanged`.
- **IPC `show` collision**: an `IpcHandler` function named `show` collides with
  `qs ipc`'s own `show` subcommand.
- **`systemctl is-active`**: exits non-zero whenever a unit is inactive, which
  `Command` treats as an error notification. Use a bare `Process` with `timeout`
  reading stdout (`Caffeine.qml`).
- **Killed script pipelines**: killing a shell script leaves its pipeline
  children alive until their next write. Wrap long-lived readers in a process
  substitution the script explicitly kills on `EXIT` (`backlight-watch.sh`).
- **`SystemTray.items` ordering**: Quickshell sorts tray items by category and
  id; `TrayOrder.qml` preserves arrival order.
- **PipeWire tracking and virtual nodes**:
  - Link state reads `Unlinked` and node `properties` read `{}` unless held by a
    `PwObjectTracker`.
  - Quickshell types only standard media classes; `Audio/Source/Virtual` and
    `Stream/Input/Video` have type `0` and `audio: null`. Check
    `properties["media.class"]` and switch default virtual sources via
    `wpctl set-default`.
- **NetworkManager (`Net.qml`)**:
  - `Quickshell.Networking` exports `Network`, shadowing a singleton of that
    name; ours is `Net`. Its backend is chosen once on first use.
  - Quickshell queries every access point at once, hitting D-Bus's 128 pending
    reply limit past ~128 APs (`TODO.md`).
  - `Update` and `AddConnection` reject WPA PSKs outside 8–63 bytes (or 64 hex
    digits; SAE accepts any length) and Quickshell only logs the error; `Net`
    validates before `connectWithPsk` (which only supports WPA/SAE).
  - `nmcli` catches SIGTERM and exits 143 normally; track `timedOut`
    rather than `exitStatus`.
- **MPRIS (`Media.qml`)**: Quickshell reads player properties only when the
  bus name first appears. Firefox omits `mpris:length` on track change until
  paused, so `Media.length` retains the last positive length for the same track.
- **BlueZ (`BluetoothDevices.qml`)**: the powered adapter enables the shell's
  KeyboardDisplay agent. BlueZ allows one per bus sender, even during reload.
  Match requests by D-Bus path: Device1 may arrive later. Reply within 55 s;
  display calls already got their reply and BlueZ 5.87 need not send Cancel.
  Retire those on pairing completion, dismissal or 60 s without progress.
  Suppress dismissed codes before replacing a prompt; default focus to rejection
  unless the request needs text input. Keep the row key stable across Device1 arrival.
  Only local attempts still tracked when paired are trusted and connected.
  Drop deliberate cancellations before `pairing` falls or they look like failures.
- **`hyprsunset`**: its IPC `temperature` getter returns the last temperature
  even after `identity`; `NightLight.qml` tracks on/off state itself.
- **Notifications (`Notifs.qml`)**:
  - A notification replaced in place is destroyed shortly after; compare its
    reference, never call methods on it once replaced.
  - `notify-send -i /path/to/file` arrives as `image://icon//path/to/file`;
    `Notifs.picture` strips the prefix back to the file path.

## Component notes

What is not obvious from reading a single file:

- **`bar/`**: per screen. Distro logo (`Machine`), workspaces (`WorkspaceOwners`
  persists connector names across unplugs for foreign `DP2-1` badges; `Bar.qml`
  refreshes workspaces/toplevels on `openwindow`/`renameworkspace` + 300 ms
  settle), clock (right-click toggles DND), `Tray` (first 3 icons + `+N`,
  expands on hover in `BarWindow`'s right-end parent zone, 600 ms linger;
  `TrayMenu` cascades with a 1-row slack region around cards), `StatusButton`
  (right-aligned animated glyphs for `Privacy`, `Caffeine`, DND/bell, VPN,
  network, Bluetooth, muted mic, volume, battery; wheel steps volume).
- **`center/`** (`center:DP-1`): `MediaCard`, per-app `NotificationGroup`s
  (order frozen while open; Clear slides visible groups and dismisses off-screen
  ones; Collapse All also closes `More`), ISO-week `Calendar` and `Forecast`
  when ≥24 em fits beside the 38 em notification list.
- **`controls/`** (SUPER+A): `Header` (battery pill or `Machine` +
  screenshot/lock/power), `Levels` (volume slider + Sound menu with `devices.js`
  symbols and `pwvucontrol`; backlight sliders via `Brightness`), `Pill` grid
  (`Controls.toggles`), one `Menu` slot per toggle row (swaps in place within a
  row, eases shut/open across rows; row order frozen while open; filter shown
  past 20 rows), `InUse` pills raising recording apps.
  - `Caffeine` (IPC `caffeine toggle|set|active`): starts/stops user unit
    `caffeine.service` (`systemd-inhibit --what=idle`), surviving shell restarts.
  - `Media`: 1.5 s settle to ignore hover previews, 2 s hold on pause/stop, 2–3
    player pin buttons + wheel cycle, OKLab 0.40/0.84 cover palette (`cover.js`)
    from cached art copy.
  - `Privacy`: active mic streams excluding `meters`/passive nodes,
    `Video/Source` without `device.api`, PipeWire or `/dev/video*` camera
    holders lasting 500 ms via `camera-users`.
- **`launcher/`**: one `LauncherWindow`, a `LauncherMode` per feature
  (`quickshell:launcher-<name>`): SUPER+D `apps` (ties ranked by `AppUsage`
  `log2(sum(2^weeks))`, warms `Papirus-Dark` icons), SUPER+V `clipboard` (single
  `cliphist list` feeds rows + background thumbnail/count cache under 64 MiB /
  50 MP; decodes to temp file before `wl-copy`), SUPER+P `monitors`
  (`hyprmoncfg`, `recommended_profile` first, reloads 1 s after hotplug),
  SUPER+Tab `windows` (`focusHistoryID` order, focused last, live
  `ScreencopyView`), SUPER+N `nixpkgs` (~130k locked `nixpkgs-unstable`
  packages, indexed 20k lines/frame in `Int32Array` offsets, ~80 MiB freed +
  `gc()` 60 s after close). `nixpkgs-run` builds with a progress notification
  and runs in a sandboxed transient `systemd-run --user` unit with Wayland
  `security-context`.
- **`notifications/`**: IPC `notifications toggleDnd|setDnd|dnd|count|clear|hidePopups`.
  Keeps `NotifEntry`s 1 s past close for exit animations; popups on focused
  monitor (max 5; over fullscreen only critical). Dedupes by stack tag, id, or
  identical app/summary/body within 2 s. Floods past 30/s (critical counted
  separately) are dropped and summarized; text truncated (`maxSummary` 500,
  `maxBody` 5000, `maxApp` 100); keeps 3/app, 100 total. Markup filtered by
  `markup.js`; sounds via `pw-play` (300 ms gap, 30 s max, regular file ≤10 MB).
  `History` saves non-transient entries for 7 days (`history.js`), copying
  client files into cache and grabbing server-only `image://` pixmaps off-screen
  in `PictureCopies` (1 px overlay on `Screens.real[0]`).
- **`osd/`**: 1.5 s on focused monitor. `Watch` suppresses values within 500 ms
  of key/readiness change; `DeviceWatch` waits 400 ms before announcing a new
  default device. Volume Up caps at 100 % without clamping levels already above
  it.
- **`power/`** (SUPER+X): five tiles with keycaps (pressed without Alt), Reload
  Hyprland, Restart to Firmware (when logind `CanRebootToFirmwareSetup` is
  `yes`/`challenge`); destructive/session actions require a second press within
  5 s (ignoring auto-repeat).
- **`shortcuts/`** (SUPER+?): `hyprctl binds -j` per open; folds numbered and
  directional binds, skips `XF86*`, balances up to 3 columns, opens once loaded.
- **`tooltip/`**: per-screen overlay (`WlrKeyboardFocus.None`), plain text
  capped at 34 em, 500 ms hover delay or immediate from a recent tooltip (GTK
  browse mode).
- **`weather/`**: MET Norway for `/etc/localtime`'s city via `zone.tab`; cached
  in `weather.json` with `Expires` and `Last-Modified` (`If-Modified-Since`),
  refreshed every 30 min and after suspend gaps.
- **`idle/`**: IPC `idle fade|cancel|hold|locked|unlocked`, driven by `hypridle`
  and `lock` (`../hypridle.nix`). Stale fades/holds lift after 10 s.

## Testing (`qs-test`)

Never test in the live session. `qs-test` (`../scripts/qs-test.sh`, flake
package `qs-test`) runs the host's Hyprland and shell in a headless `labwc`
with isolated D-Bus (session and system), `XDG_RUNTIME_DIR` and PipeWire.
Nothing reaches the live session:

- `labwc` lends Hyprland a GPU (Hyprland binds `xdg_wm_base` 6; sway and cage
  offer 5). `libseat` points at a nonexistent `seatd` socket so Hyprland never
  asks logind for DRM; `HYPRLAND_NO_SD_*` keep it off the user's systemd.
- Config: the host's `hyprland.lua` minus `hyprland.start` handlers and monitor
  rules, plus the test's headless monitors (ids from 0, as on the machine).
- Input: `qs-input` (`../scripts/qs-input.c`), a single persistent virtual
  pointer and keyboard over a socket (creating a device per call drops seat
  capabilities and loses events), using the host's keymap (`super+shift+plus` is
  SUPER+?).

### Quick reference

```bash
export QS_TEST_DIR=<scratchpad>/qs-test
qst() { "$(nix build --no-link --print-out-paths "path:$PWD#qs-test")/bin/qs-test" "$@"; }

qst up                                     # start isolated Hyprland + shell from checkout
qst sync                                   # copy edited QML in, restart qs, print warnings
qst lint                                   # run qmllint + qs-design-lint on checkout
qst down                                   # stop and delete session(s) and state

qst run                                    # run all scenarios in parallel (-j N), longest first
qst run --changed --fail-fast              # run scenarios affected by checkout changes
qst run --failed                           # re-run last failures (--failed-first runs all, failed first)
qst run chaos 'controls:VPN'               # run a file, or cases matching a regex
qst red [REV] controls:VPN                 # verify cases fail on REV's QML (default HEAD)
qst jobs [FILE[:REGEX]...]                 # list matching cases in run order
qst timings                                # slowest cases and phases from last run

qst state [JQ_FILTER]                      # shell state JSON via Probe.qml (over probe.sock)
qst wait '.panel == ""' [SECONDS]          # poll until filter holds (default 5 s) and census clean
qst stays '.panel == "apps"' 2             # assert filter holds continuously for N seconds
qst problems                               # logged warnings minus known-warnings and expects
qst census                                 # layout/colour/contrast/image problems on screen
qst trace                                  # this case's qst calls with timestamps
qst actions                                # commands the session tried to run

qst ipc panels open apps                   # qs ipc call with timeout
qst gallery                                # open common/ component gallery (tests/GalleryWindow.qml)
qst key super+d                            # key chord through Hyprland binds
qst key ctrl+n Down Return                 # sequence of keys
qst hold p 1500                            # hold key down for ms (triggers client auto-repeat)
qst type fire                              # type text
qst pointer 960 21                         # move pointer in layout coordinates
qst click [left|right|middle] [X Y]        # click at pointer, coordinates, or named area
qst click ControlsPanel:pill:wifi [DX DY]  # click named area ([WINDOW:]objectName, enabled first)
qst area ControlsPanel:row:wg0             # print "x y" of named area (lists available on miss)
qst areas [REGEX]                          # list mouse areas: x, y, label, enabled, clicks, hand
qst cursor 960 21 [hand]                   # print (and optionally assert) cursor shape at x y
qst cursors [WINDOW]                       # verify every clickable area in WINDOW gets a hand cursor
qst drag 1631 112 320 0 250                # drag from x y by dx dy over ms
qst wheel 3                                # scroll wheel notches (positive = down)
qst spin 5                                 # send N one-notch events in one burst
qst motion start                           # record per-frame item boxes; `qst motion stop` fails on jumps
qst shot [NAME] [OUTPUT|"X,Y WxH"]         # save PNG in $QS_TEST_DIR/shots, print path
```

### Controlling fakes and fault injection

```bash
qst reset                                  # reset monitors, windows, fakes and qs state
qst monitor add DP-2 2560x1440 1.25        # hotplug; also remove|disable|enable DP-2, focus DP-2
qst output 2560x1440 1.5                   # change first monitor's mode and scale
qst flood 3000 --urgency 2                 # D-Bus notification flood (--apps, --summary, --body, --rate)
qst tray                                   # start test tray item (`tray add|remove|clear|log`)
qst pipewire restart                       # stop|start|restart PipeWire; `wireplumber stop|start`
qst backlight intel_backlight 40 [MAX]     # fake backlight (`NAME remove`)
qst camera open zoom [video1]              # fake camera user (`close`, `add video1 [locked]`, `unlock`, `remove`)
qst battery 15 discharging 1800            # PERCENT [charging|discharging|full|pending [SECONDS]] | remove
qst network ...                            # wifi add|remove|hide|strength|clear|many|json,
                                           # device add|remove, cable on|off, profile, vpn ok|fail|secrets,
                                           # up, connectivity none|portal|limited|full, switch on|off,
                                           # delay MS, lag MS, dump, stop|start|restart|kill
qst bluetooth add MAC NAME ICON MODE       # ok|pin (1234)|passkey (000042)|confirm|delayed|display|progress|fail|slow|crowded
qst bluetooth incoming MAC KIND            # authorize|service|pin|display|entered:N (passkey progress)
qst bluetooth deliver MAC                  # release a delayed PIN request
qst bluetooth release                      # withdraw the agent; fail-registration rejects the next registration
qst bluetooth complete MAC                 # finish display or progress without Cancel
qst bluetooth agent-log [clear|wait JQ]    # JSON calls with replies and errors; clear or wait for a match
qst bluetooth remove MAC                   # also adapter add|remove, start|stop|kill
qst player ...                             # add NAME IDENTITY Playing [ART] [JSON], status, track, remove, clear
qst upower stop                            # stop|start; `logind stop|start [ANSWER]`
qst hole org.bluez system                  # black-hole D-Bus name (`hole NAME off`)
qst fail TOOL MODE [GLOB]                  # exit|crash|missing|garbage|hang|slow|truncated|huge|lie|say=TEXT|off
qst expect [--may] REGEX                   # require (or allow) a matching warning in this case
qst kill [SEGV]                            # SEGV tests in-place relaunch; bare kill + `qst restart`
qst clock +8h                              # with QS_TEST_CLOCK=1: shift libfaketime (`at "..."`)
qst suspend +8h [SECONDS]                  # freeze shell + helpers while advancing clock
qst disk fill                              # with QS_TEST_DISK=256k: fill state/cache tmpfs (`free`, `CMD...`)
qst fuzz 400 [SEED]                        # random actions + invariant checks 130 ms after each
```

### Session fakes and environment

- **Mocked CLI tools**: `systemctl`, `loginctl`, `pw-play`, `xdg-open`,
  `nixpkgs-run`, `brightnessctl`, `curl`, `nixpkgs-index` and `hyprmoncfg` log
  to `qst actions`. `hyprmoncfg status` returns `../tests/hyprmoncfg/status.json`
  with desktop profiles from `hosts/desktop/monitors.nix`. `curl` answers MET
  Norway with 12 hours from now (expiring in 1 h, 304 to `If-Modified-Since`;
  each case drops cached forecast). `nixpkgs-index` writes a small package list
  once per session. No case reaches the network. `systemd-run --scope` logs and
  runs in the session (only logs while `$QS_TEST_DIR/no-launch` exists, as
  during `fuzz`). `hyprctl` is the test Hyprland's (`hl.dsp.exit()` only
  logged). `cliphist` uses a session-local DB wiped per case. `systemctl --user
  start|stop|is-active` tracks unit state in `$QS_TEST_DIR/units`.
- **Shell environment**: runs at `QT_SCALE_FACTOR=1` unless `QS_TEST_SCALE`,
  with `TZDIR`, `QS_PIPEWIRE_IMMEDIATE_RECONNECT=1`, and state/cache in
  `$QS_TEST_DIR/state` and `cache` (unlocked and emptied on `reset`). `TZ` and
  `LC_ALL` set on `qst case` reach `qs`. Children inherit
  `QS_TEST_SHELL=$QS_TEST_DIR` so cases can count watchers and `stop_qs` can
  sweep survivors. Probe IPC helpers: `bar fakeOutputs 1000` / `realVolume`,
  `probe chain FIRST THEN`, `probe launch PROGRAM`.
- **System bus (`qs-dbusmock`)**: fresh per case: NetworkManager
  (`../tests/networkmanager.py`: wired + `wg0` up, three networks, unless
  `QS_TEST_NETWORK=none`; hidden profile probed and failing as not found; WPA
  key length validated like NM's `verify_secrets`), UPower
  (`../tests/upower.py`: 76 % discharging), BlueZ (`../tests/bluez.py`: one
  adapter unless `QS_TEST_BLUETOOTH=none`), logind (`../tests/logind.py`:
  `CanRebootToFirmwareSetup` = `yes`). `nmcli` is real except `connection up`
  (routed to the mock) and `device modify|reapply` (logged).
- **Session bus & audio**: MPRIS players (`../tests/mpris.py`) started on
  demand. PipeWire (`../tests/pipewire.conf`) and WirePlumber
  (`../tests/wireplumber.conf`) provide null outputs (`Speakers` default at
  64 %, `Headphones`, `HDMI / DisplayPort`), test-tone mics (`Microphone`
  default, `Headset Microphone`), and a virtual `Noise Cancelling` source (to
  remove a default mic, `pw-cli destroy test-headset-mic`). Portals, gvfs and
  dconf run with `PIPEWIRE_CONFIG_DIR` setting `module.rt = false` (avoiding a
  25 s portal Realtime timeout on reset) and receive Hyprland's display via
  `dbus-update-activation-environment` (without `--systemd`).
- **Hardware watchers**: `backlight-watch` and `camera-users` run against
  `$QS_TEST_DIR/backlight` and `$QS_TEST_DIR/dev`; `udevadm monitor` replays
  lines appended by `qst backlight`. Brightness keys cannot write real sysfs or
  mock logind, so drive `quickshell:osd-brightness` and `qst backlight`
  directly. `hyprsunset` runs in the session.

### Session notes

- `sync` copies QML and restarts `qs` (hot reload retains old inline component
  types); `reset` does not re-copy and clears `qs-input`'s locked modifiers.
  Changes to `palettes`, `Symbols`, `qs-input` or Hyprland config require `down`
  and `up`.
- `run` copies the working tree per case; to test a commit while editing, use a
  `git worktree` with `QS_TEST_REPO` pointing at it.
- One `qst` at a time per `QS_TEST_DIR` (`run` holds a lock). `run -j N` uses
  `$QS_TEST_DIR/w1…wN` and leaves workers up for reuse; run `qst down` when done
  so leftover sessions do not exhaust Xwayland's 33 display slots
  (`"CBackend::create() failed"`).
- Each window in the test copy gets a `ProbeWindow` (`../tests/ProbeWindow.qml`)
  naming its file so the probe labels items `File/Type`.
- Never `pgrep -f <pattern> | xargs kill`: use `qst down`, which matches
  `/proc/PID/environ` by `XDG_RUNTIME_DIR` and `DBUS_SESSION_BUS_ADDRESS`, and
  kills `qs`'s process group so inotify watchers do not outlive it.
- Shots: the cursor a surface asked for shows only after pointer motion over it
  once mapped; thin grey lines are headless-output artifacts. `notify-send -A`
  blocks until invoked or closed: background it.
- `QS_TEST_COLD=1 qst case` resets without reading the probe first, testing a
  shell whose lazy singletons have not been touched.

### Census, invariants and scenarios

`qst state` queries `../tests/Probe.qml` (over `probe.sock` via curl when up):
`panel`, `screens`, `monitors`, `workspaces`, `windows`, `popups`, `history`,
`dnd`, `dndFlips`, `volume`, `microphone`, `osd`, `brightness`, `caps`,
`privacy`, `status` (`glyphs`, `opaque`), `notificationPictures`, `clocks`,
`controls`, `tray`, `trayMenu`, `focused`, `focusedTitle`, `ring`, `hovered`,
`tooltip`, `sliders`, `results`, `selected`, `weather`, `center`, `centerMore`,
`machine`, `field`, `problems`, `layers`, `hypr`.

Every `qst state`, `wait`, and `stays` snapshot checks:

- **`problems` (census)**: zero-sized text, wrapped single-line labels, lines
  overflowing their box or clipped short, fonts under 8 pt, contrast below 3:1
  (`Theme.fgFaint` and fading text aside), colours or radii outside `Theme`
  (`Media.tint` allowed; active `Behavior on color` checked against
  `targetValue`), `Image`s with empty/failed/hung (>5 s) sources, disabled
  `MouseArea`s with a hand cursor, `Card`s extending outside their window,
  overlapping text, `undefined`/`NaN`/`[object`/`Invalid Date` in labels, or
  non-layer windows.
- **`invariants` (`../tests/invariants.jq`)**: open panel matches its layer and
  screen, one bar / click-away / notification layer per real screen, dim on all
  screens or none, tooltip layer iff tooltip shown, screens match enabled
  Hyprland monitors, nothing on `FALLBACK`, ≤5 popups and ≤3/app, history ≤100,
  status glyphs match backends, clocks pressed iff center open, sliders have
  values, probe answers within 2 s, countdowns monotonic.

`wait`/`stays` fail on any census problem lasting 500 ms, and immediately on
countdown regressions. Each case also fails on unexpected warnings (outside
`../tests/known-warnings` and `qst expect`), `VmHWM` past `QS_TEST_PEAK` MiB
(1024), duplicate watchers (`camera-users`, `nmcli monitor`, `udevadm`), `qs`
exiting (unless `qst kill`), or an unregistered `IpcHandler`.

`../tests/scenarios/*.sh` run under `set -euo pipefail` with `qst` on `PATH`.
Each `qst case "..."` resets; lines before the first case are shared helpers.
Assert with `wait`/`stays`, never `sleep` (refused without `# sleep: why`).
Cases timing against the machine declare `# alone: why`. Failures print the
failing line, `qst trace`, and the state keys read by the filter (full state in
`$QS_TEST_DIR/failed-state.json`, log in `~/.local/state/qs-test/last-run.log`).
Click by named area (`ControlsPanel:pill:wifi`), not ad-hoc `qst areas` awk
filters. Every bug fix gets a scenario case verified with `qst red`.

| Scenario | Covers |
| --- | --- |
| `binds.sh` | every global bind opens its own panel and closes it, held down too |
| `caffeine.sh` | Caffeine's unit, pill and status cup, a cold shell's IPC |
| `chaos.sh` | hostile and broken clients: floods, megabytes of text, bad icons, panel and hotplug storms, 40-window workspaces, 60 outputs, damaged state, 200 tray items, 300 hostile network names, 1000 outputs, 50 VPNs, 100 BT devices, 30 players, small and 4K screens, the shell stopped 10 s under a flood, services and a notification server that hold their names and never answer, NetworkManager and BlueZ killed mid-call, a second shell run by hand, apps named `__proto__` |
| `clock.sh` | the wall clock moved under the shell: a suspend's gap, the shell frozen through one, set back, midnight, both clock changes, the uptime under a moved clock |
| `controls.sh` | the control centre: open/close paths, status glyphs, header (battery or machine), every pill and menu against the fakes, a password tried as the centre shuts, two VPNs at once, a failed connect mid-scan, hidden networks (one named as one in view, joined late), WPA keys NetworkManager refuses, WEP, a sign-in dropped and joined again, a hung VPN list, two Wi-Fi cards, the sound menu's headings, symbols and Audio Settings, services stopping under it, PipeWire absent at start, WirePlumber dying alone, Return on a sound output, the player the center's card shows, its buttons and pin, the cover's colour, a cover that is a FIFO, barely-players |
| `cursors.sh` | the bar and every panel's cursors, a closed hand mid-drag |
| `design.sh` | every surface on screen, scaled too, in three other locales, for the census |
| `failures.sh` | the shell's tools failing, hanging, slow, cut short, enormous (`qst fail`), the cached forecast, the shell crashed and killed, its state and cache locked, a full disk, a command's error as written, an app not installed |
| `history.sh` | saved history across restarts and in-place reloads, kept pictures, damaged files, a picture arriving with no monitor on, a file's copy outliving it, pipes in a saved history |
| `hotplug.sh` | unplug, disable, replug under every panel, menus and popups; the center per screen; the server with no monitor at start; panels for absent screens; a portrait screen at a negative origin; Hyprland reloading |
| `idle.sh` | the idle dim under `motion`, clicks through it, the lock command's holds, a hold whose lock never comes |
| `interactions.sh` | fixes that had no case: popups, wheel past 100 %, clip scope, 1024x600 and 1080p at scale 3, power keys (held, rearmed, firmware), a banner's click, hover after a panel closes, a drag let go outside the centre, Space held on a switch, a long menu by keys, a process run again from its exit, a status glyph back mid-fade |
| `launcher.sh` | typing as it opens, open time, clicks on another monitor, nixpkgs search at full size and on a broken list, the selection under a retitling window, the clipboard's counts, Return twice |
| `motion.sh` | center groups expanding, the OSD fading, toggle menus handed between and within rows |
| `notifications.sh` | per-app limits, five popups, stack tags, DND, the bell, flood sounds, bare-path pictures, Clear, groups holding their places, Collapse All shutting More, a right click on the clock, a hovered banner, updates by id (closed at once, past the flood limit), markup in labels, hostile hints, pictures and app icons that are pipes, paths with a space, # and %, an app icon naming another's picture |
| `osd.sh` | what shows and what must not (a mic level moving, the volume key past 100 %) |
| `privacy.sh` | mics real and virtual, casts, cameras via PipeWire and `/dev`, an app named over several lines |
| `soak.sh` | one shell used for long: `fuzz`, every panel fifty times (memory, open files), idle CPU, the package list's memory given back |
| `tray.sh` | the tray strip, its menus and keys, Escape in a submenu, an opener hovered back onto, an overshoot into the slack over a window, past it, beside a submenu, the keyboard back to a window, a tray menu named over IPC |
| `workspaces.sh` | windows opened while the shell starts, the wheel spun hard |

### Hyprland behaviour in tests

- With no monitor enabled, Hyprland creates a headless `FALLBACK` output.
- Removing any monitor moves focus to the first remaining monitor.
- Connector names keep their first assigned monitor id unless taken; `reset`
  holds ids with placeholders so `0, 1, …` stay deterministic.
- Monitor rules in tests always include `disabled = false`.
- In `jq`, `|` binds looser than `==` and `,` looser still: parenthesize
  `(.popups | map(.screen)) == [...]` and `[(a | max), (b | max)]`.
