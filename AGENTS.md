# AGENTS.md

Technical reference for agents. User-facing quickstart: [README.md](./README.md).
Shell design standard: [`quickshell/STYLE.md`](./modules/features/hyprland/quickshell/STYLE.md); a new widget starts at its "Start here" table.

## What this is

One flake holding all of `leier`'s NixOS and home-manager configurations, in
the [dendritic pattern](https://github.com/mightyiam/dendritic): one top-level
`lib.evalModules`, and every module of every class is a value of it. No
flake-parts; the substrate is hand-rolled in `flake.nix`, `import-tree.nix` and
`modules/flake/`.

## Non-negotiables

- **A file is a feature.** One `.nix` under `modules/features/` describes every
  class it touches (`nixos`, `homeManager`). No side files per class.
- **Share constants through the top-level configuration, never `specialArgs`.**
  Data several features read is a declared top-level option (`identity`,
  `palettes`, `hyprland.workspaces`), read as `root.config.<option>`.
- **Anything a host or importer sets is an option of the feature's class
  module.** Top-level values are global and baked into exported aspects, so
  per-host knobs live in the aspect (`programs.pi-coding-agent.settings`,
  `neovim.outOfStorePath`, `hyprmoncfg.profiles`, `quickshell.scale`), set from
  the host's home aspect or the importer.
- **Install through the module when one exists** (`programs.<x>.enable`,
  `services.<x>`), so others can read `config.programs.<x>.package`. Skip
  modules that take over mutable app state (discord/obsidian settings).
- **A feature delivers everything it relies on.** Any aspect imported alone
  works: tools it calls are on its own PATH (wrapper or `extraPackages`),
  commands are store paths (`lib.getExe config.programs.<x>.package`), fonts it
  names it installs, paths come from `config` (`config.xdg.configHome`), not
  env vars another feature exports. Only the base OS (coreutils, curl, tar,
  systemd) is assumed.
- **`imports` in a host is the whole machine.** Host builders inject only
  hostname, platform and a `stateVersion` default.
- **No AI credit.** No `Co-Authored-By`, no "Generated with", in commits, PRs or
  files, whatever a tool's default says.
- **No comment is the best comment.** If needed: one line, why, never what.
- **Never hardcode the username.** Read `config.identity.username`.

## Repo map

```
flake.nix                 entry point: evalModules { class = "flake"; ... }
import-tree.nix           dir -> module that imports every .nix beneath it
README.md, AGENTS.md      user doc, this file
TODO.md                   plain bullets: leads, what is left open; upstream candidates under `## Upstream`, always last

modules/flake/            the substrate
modules/features/         one flat file per feature (+ hyprland/, moonshine/, neovim/, pi-agent/, tmux/)
modules/profiles/         base.nix, workstation.nix
modules/theme/            palette, fonts, gtk, qt, cursor
modules/hosts/            desktop/, thonkpad/
```

## The substrate

- **`flake.nix`**: `evalModules { class = "flake"; specialArgs.inputs = inputs; modules = [ (import ./import-tree.nix ./modules) ]; }).config.flake`. Every file under `modules/` is a top-level module reading `config`, `lib`, `inputs`. Inputs: `nixpkgs` (26.11), `nixpkgs-unstable`, `home-manager` (26.11), `disko`, `nix-index-database`, `hyprland` (pinned tag; dev-only `pre-commit-hooks` pruned with `follows = ""`), `hyprsplit` (`nixpkgs` follows `hyprland/nixpkgs`), `moonshine` (upstream `main`; `nixpkgs` follows ours, only its sources used).
- **`import-tree.nix`**: recursively imports every `.nix` under a directory; names starting with `.` or `_` are skipped (`_` holds non-module Nix).
- **`modules/flake/outputs.nix`**: `flake.modules.<class>.<aspect>` (`lazyAttrsOf (lazyAttrsOf deferredModule)`) merges definitions across files (e.g. `features/hyprland/*.nix` → `homeManager.hyprland`) and tags each with `_class = class` (wrong-class import = type error), `_file`, and `key = "flake.modules.${class}.${name}"` (dedups diamond imports). Exported as flake output `modules` (Nix warns `unknown flake output 'modules'`; intended). Importers override `root.config` values via aspect options or `lib.mkForce`.
- **`modules/flake/per-system.nix`**: evaluates `perSystem` (`deferredModule`) per entry in `systems` (`[ "x86_64-linux" "aarch64-darwin" ]`) with `{ inputs, system, root }`, `pkgs` (`allowUnfree`), and options `packages`, `checks`, `devShells`, `formatter`. Don't redeclare `systems`.
- **`modules/flake/nixos-hosts.nix`**: `nixosHosts.<name>` → `lib.nixosSystem` importing `flake.modules.nixos."nixosConfigurations/<name>"`, with `mkDefault`s for `networking.hostId` (first 8 hex chars of `sha256(hostname)`), `networking.hostName`, `nixpkgs.hostPlatform`, and `system.stateVersion = lib.trivial.release` (`home-manager.nix` does the same for `home.stateVersion`, so a release bump bumps both with migrations).
- **`modules/flake/offline-installer.nix`**: per host, `nixosConfigurations.offlineInstaller-<host>` — minimal install CD carrying the host's `toplevel` and disko `destroyFormatMount`, substituters/channels/ZFS off, root autologin, host keymap/locale/timezone, and `offline-installer` (disko asks `yes`, then `nixos-install --no-root-passwd --no-channel-copy`).

### Top-level options

| Option | Type | Notes |
| --- | --- | --- |
| `identity` | `{ username, fullName, email }` | Primary user; read by `users`, `git`, `home-manager`, profiles |
| `palettes` | `attrsOf (attrsOf str)` | `adwaita_darker`: libadwaita 1.10 dark named colours (translucent as CSS `#rrggbbaa`), accents and GNOME palette, GNOME Shell 51 opaque surfaces as `shell_*`, ghostty "Adwaita Dark" terminal colours. Opaque surfaces are upstream less `depth` (28/channel, after [Darkwaita](https://github.com/varunbpatil/Darkwaita)): `view_bg_color` `#010104`, popover `#1a1a1e`; terminal bg half as much (`#0f0f12`). Read by quickshell, hyprland, hyprlock, hyprtoolkit, GTK, wezterm, tmux |
| `hyprland.workspaces` | int 1–9 (a digit key each) | Workspaces per monitor; hyprsplit, binds, bar |
| `nixosHosts.<name>` | submodule `{ system }` | Drives `flake.nixosConfigurations` |
| `systems` / `perSystem` | `listOf str` / `deferredModule` | Per-system outputs (`packages`, `checks`, `devShells`, `formatter`) |

## Features (`modules/features/`)

Each file exports `flake.modules.<class>.<aspect>`; files needing shared values
take `root@{ inputs, lib, ... }:` and read `root.config.<option>`.

| Feature | Classes | Aspect(s) | What it does |
| --- | --- | --- | --- |
| `bluetooth.nix` | HM | `bluetooth` | `bluetui` when the host has `hardware.bluetooth` (`osConfig`); the control centre's Bluetooth Settings |
| `boot.nix` | nixos | `boot`, `systemd-boot` | GRUB on EFI (themed); `systemd-boot` `mkForce`s GRUB off, conflicts by design, unused |
| `desktop-apps.nix` | HM | `desktop-apps` | GUI apps every workstation gets (imports `librewolf`); LibreWolf, Loupe, Celluloid and Papers the default browser, image viewer, video player and PDF viewer through `~/.local/share/applications/mimeapps.list` (below the mutable `~/.config/mimeapps.list`, which apps write and "Open With" overrides); Celluloid on an mpv.conf (`hwdec=auto-safe`, its default is software; `profile=fast`) and graphics offload via dconf |
| `display-manager.nix` | nixos | `display-manager` | ly (its session, Hyprland under UWSM, from `hyprland/`) |
| `doas.nix` | nixos | `doas` | doas replaces sudo (`doas-sudo-shim`); wheel `noPass`, no `keepenv`, passes only `LANG`, `NIX_PATH`, `SUDO_*` (plus the module's own `SSH_AUTH_SOCK`, `TERMINFO`, `TERMINFO_DIRS`) |
| `documentation.nix` | nixos, HM | `documentation` | NixOS manual, info pages and `/share/doc` off; man pages kept, with `apropos` caches (the system's built by a `mandb` service, the home's with each generation) |
| `gaming.nix` | nixos | `gaming` | Steam + proton-ge |
| `git.nix` | nixos, HM | `git` | git, identity from `identity`; `main`, pull rebases, push sets upstream, fetch prunes, zdiff3 conflicts, histogram diffs |
| `home-manager.nix` | nixos | `home-manager` | HM for `identity.username`, `useGlobalPkgs`/`useUserPackages`, `backupFileExtension = "hm-bak"`; pulls `nixosConfigurations/<host>/home` |
| `homelab.nix` | HM | `homelab` | just, kubectl, helm, virtctl, kubelogin, `programs.gh`, ssh `loft01` forwarding 6443; both homes import it |
| `hyprland/` | nixos, HM | `hyprland` (+ `hyprland.workspaces`, HM `hyprmoncfg.profiles`, `quickshell.scale`) | below |
| `journald.nix` | nixos | `journald` | 90-day retention |
| `librewolf.nix` | HM | `librewolf` | `programs.librewolf`, profile `default`: extensions force-installed from AMO's latest by policy (uBlock Origin, its "My filters" overwritten from the policy's `3rdparty` storage, Bitwarden, SponsorBlock, 4chan X, Pokemon Showdown Type Helper, the theme Dark Theme Extra Dark), Startpage, cookies kept on close and Widevine allowed (LibreWolf turns both off); resistFingerprinting and the memory-only cache stay |
| `locale.nix` | nixos | `locale` | `no`/`nodeadkeys`, `en_DK.UTF-8`, Europe/Oslo, timesyncd; hyprland reads xkb via `osConfig` |
| `moonshine/` | nixos | `moonshine` | below |
| `nautilus.nix` | nixos, HM | `nautilus` | Nautilus, Sushi (Space) and LocalSearch (full-text search; its `ConditionEnvironment=XDG_SESSION_CLASS=user` reset, as only gnome-session imports it) through `services.gnome.{sushi,localsearch}`: GNOME 51's Sushi is GTK4, which attaches to Nautilus over xdg-foreign v2 and floats by itself (50's GTK3 wants v1, which Hyprland lacks); the GNOME module's thumbnailers (glycin, GStreamer, EPUB; PDF from desktop-apps' Papers); gvfs; `inode/directory`; xdg-desktop-portal-gnome for FileChooser alone, so GTK4's file dialogs are Nautilus (floating over a parent, tiled without one). HM: Create Link and Delete Permanently in its menus, Scripts → Copy Path (the selection's paths to the clipboard, one per line); Sushi never takes the focus, not even as it asks on each file, so Nautilus' keys move it and Space closes it |
| `neovim/` | nixos, HM | `neovim` (+ HM `neovim.outOfStorePath`) | below |
| `network.nix` | nixos | `network` | resolved with DNS-over-TLS to Quad9, no plaintext fallback; NetworkManager (stable MACs, wifi powersave off, no auto wired profile; connectivity checked against Arch's plaintext `nm-check.txt`, without which no captive portal is ever reported); nftables; no ping |
| `nix.nix` | nixos | `nix` | weekly GC, and one under 10 GiB free up to 50; store optimised daily (`nix.optimise`, not on every write); daemon at batch CPU and idle IO; 256 MiB download buffer; `@wheel` trusted; flakes, cache, no global registry; `nixpkgs` registry/`NIX_PATH` from `nixpkgs.flake.source` |
| `nix-index.nix` | HM | `nix-index` | small prebuilt DB + wrapped comma |
| `nixpkgs.nix` | nixos | `nixpkgs`, `unstable-nixpkgs` | `allowUnfree`; overlay `pkgs.unstable`. Prefer default `pkgs` unless a package needs unstable (today pi-coding-agent and claude-code, `pi-agent/`) |
| `oomd.nix` | nixos | `oomd` | systemd-oomd on the root and user slices (Fedora's), so a runaway is killed before the machine thrashes |
| `packages.nix` | nixos | `packages` | jq, fzf, fastfetch, tree; NixOS' `defaultPackages` (perl, rsync, strace) off |
| `pi-agent/` | HM | `pi-agent` (imports `programs.pi-coding-agent`) | below |
| `plymouth.nix` | nixos | `plymouth` | plymouth + quiet boot |
| `podman.nix` | nixos | `podman` | docker compat, DNS in its networks (the module opens 53 on `podman*`), short image names outside the shortnames list searched on Docker Hub, then Quay |
| `sound.nix` | nixos | `sound` | pipewire + rtkit |
| `ssh.nix` | HM | `ssh` | the ssh client (no HM default block), ssh-agent (systemd on Linux, launchd on macOS), keys added on first use, `git@github.com`; `homelab` imports it |
| `tmux/` | HM | `tmux` | below |
| `users.nix` | nixos, HM | `users` | user, groups, hashed password, zsh + starship (oh-my-zsh runs compinit), root locked |
| `wezterm.nix` | HM | `wezterm` | "Adwaita Darker" from the palette, Hack, notifications only while unfocused |
| `xdg.nix` | HM | `xdg-user-dirs` | XDG user dirs, created |
| `zsh.nix` | HM | `zsh` | oh-my-zsh (its completion audit off: only the store), autosuggestions, highlighting, 100k history with timestamps and no duplicates, fzf keys over `fd` |

### `moonshine/`

[Moonshine](https://github.com/hgaiser/moonshine) from its flake (upstream
`main`), via its NixOS module (which disables nixpkgs' and builds the package
against our nixpkgs, so its glibc matches the host's drivers). Each Moonlight
stream gets its own headless compositor at the client's mode. One app: Steam
`-gamepadui` in gamescope, `DISABLE_FERRISCOPE_WSI`, `--xwayland-count 2` (on
one Xwayland a game loses X focus to the overlay and never comes back), Deck UI
(Big Picture `-tenfoot` froze the stream). User joins `input` (virtual pads);
the service itself runs in `moonshine`, the group its sleep-inhibit polkit rule
allows, so `moonshine healthcheck` from a terminal fails that check while the
service passes it. A desktop Steam is shut down first
(single instance). Logs: `journalctl --user -u moonshine-session`. The host sets
`services.moonshine.openFirewall` and `uid` (allocated, not declared;
`hosts/desktop/streaming.nix`).

### `tmux/`

Themed from the palette. Bare `tmux` attaches to `main` (a wrapper). Vim keys
on `C-b` (prefix table reset, no arrows), `prefix ?` command palette (`fzf`
popup over `list-keys -T prefix`, previewing the command), `prefix /` extrakto
(`@extrakto_clip_tool_run tmux_osc52` on Linux), `choose-tree` (`f`/`F`) to
jump, copy-mode selection to the clipboard via OSC 52 (plus `pbcopy` on macOS,
as Terminal.app ignores OSC 52), `prefix e` opens scrollback in nvim (only with
`programs.neovim`), grey pane borders without titles (the focused pane's at the
bar's right, a blue rule under the bar), unfocused panes dimmed 30 % (`dim=`,
over the palette as `pane-colours`), rounded popups, tmux 3.8's theme kept off
what the config does not style (popup fill, empty window space, tree and
display-panes borders, marks), bells from background windows marked (pi rings
one), `prefix o` jumps to one. resurrect + continuum load last via `run-shell`
(HM `plugins` load before `extraConfig`). A post-save-layout hook saves each pi
pane as `pi --session <@pi_session>`, so panes sharing a directory keep their
own session.

### `neovim/`

In-tree Lua config. `xdg.configFile."nvim".source` is the module dir, or
`neovim.outOfStorePath` (a checkout) for live editing. git, LSP servers,
formatters, `gcc`, `go` (gopls' root detection), `tree-sitter`, `fzf`, and on
Linux `qt6.qtdeclarative` (`qmlls`, `qmlformat`) and `wl-clipboard` are
`extraPackages` (nvim's PATH only); ripgrep and fd come from `programs.ripgrep`
/ `programs.fd`. LSP overrides in `after/lsp/`. HM's own `init.lua` is
sideloaded (`sideloadInitLua`). Plugins: `vim.pack` (0.12+), pinned by the
committed `nvim-pack-lock.json`:

- writable checkout: `vim.pack` uses it in place;
- read-only store: `init.lua` points `vim.pack` at a copy in
  `~/.local/share/nvim/nvim-pack-config/`, reseeding it and running
  `vim.pack.update(nil, { target = "lockfile", force = true })` when the
  committed lockfile changes.
- To update from a store install: `:lua vim.pack.update()`, copy the lockfile
  from that dir into `modules/features/neovim/`, commit, `:TSUpdate`.

### `pi-agent/`

Configures HM's `programs.pi-coding-agent` (home-manager 26.11+) with
`pi-coding-agent` from `pkgs.unstable` (or `inputs.nixpkgs-unstable` with
`allowUnfree` on macOS). `extraPackages` suffixes `git`, `nodejs`,
`claude-code`, `wl-clipboard` (Linux) and agent tools (python3 with pyyaml, jq,
yq-go, dig, `file`, openssl, unzip, xxd) on pi's PATH only (nixpkgs' wrapper
already prefixes `rg` and `fd`). Sets `PI_CLIPBOARD_OSC52=1`,
`PI_CODEMODE_MAX_WORKERS=4`, and `~/.config/rpiv-ask-user-question/config.json`
(`collapseKey = "alt+o"`, since `ctrl+]` is `AltGr+9` on `no`). Writes into
`config.programs.pi-coding-agent.configDir` (`~/.pi/agent`): `settings.json`
(`mutableSettings = true`; `mkDefault`s for `pi-claude-bridge`'s Claude Opus 5.5
at `high`, 700k compaction reserve on 1M context), `keybindings.json` (undo on
`alt+z` too, as wezterm takes `ctrl+-`), `AGENTS.md` (`context`),
`claude-bridge.json` (store `claude-code` path, `waitForUsageReset = true`),
`subagents.json` (`workflowToolExposure = "deferred"`), the `obvious` prompt,
the `commit-style`, `design-board` and `nixos-release-upgrade` skills, `bell.ts`
and `tmux-session.ts` (when `programs.tmux.enable`). pi packages are pinned in
`settings.packages` (`pi install <source>` on version bump; with
`mutableSettings = true`, dropped keys/packages must be removed by hand or `pi
remove`). Authenticate per machine via `claude auth login` (`claude-bridge/...`
models, never `anthropic/...`).

### `hyprland/`

Files: `default.nix` (nixos + HM base), `bindings.nix`, `rules.nix`,
`hypridle.nix`, `hyprlock.nix`, `hyprmoncfg.nix`, `hyprtoolkit.nix`,
`plugins.nix`, `quickshell.nix`, `swappy.nix`, `assets/`, `patches/`,
`scripts/`, `tests/`, `quickshell/`. The HM half reads `osConfig` (compositor
package, xkb, fprintd, NetworkManager), so it needs the NixOS half.

- **Lua settings API** of the pinned Hyprland: binds and events via
  `lib.generators.mkLuaInline` and `_args`. `bindings.nix`' `mkBind` gives every
  bind a `desc` (shown by `hyprctl binds`, so SUPER+?) and generates workspace,
  direction and XF86 binds. `SUPER+Return` (and `nixpkgs-run`'s store-path
  wezterm) is added when `programs.wezterm.enable`.
- **hyprsplit** (`plugins.nix`): declares `hyprland.workspaces`, loads the Lua
  library as `hs` (`hs.dsp.focus`, `hs.dsp.window.move`). Monitor *k*'s
  workspaces are `k*n+1 … (k+1)*n`, shown as `1 … n`; *k* is the monitor id,
  which Hyprland reuses per connector name.
- **Session daemons** on `graphical-session.target` (`hyprland-session.target`
  off): quickshell, cliphist (wiped at start), hyprmoncfgd, hypridle,
  hyprpolkitagent, hyprpaper (restarted on config reload), hyprsunset
  (`--identity`, untinted). No nm-applet.
- **UWSM** runs Hyprland as `wayland-wm@Hyprland.service`, bound to
  `graphical-session.target`: Hyprland exiting or crashing stops every session
  service. ly's session (`mkForce`d `sessionPackages`) runs `uwsm start -e -D
  Hyprland -- Hyprland` (bypassing `start-hyprland`, so `disable_watchdog_warning
  = true`), and `hyprland.start` runs `uwsm finalize`.
  `systemd-xdg-autostart-generator` is masked.
- **Monitors**: [hyprmoncfg](https://github.com/crmne/hyprmoncfg) (built against
  pinned Hyprland, patched in `patches/hyprmoncfg-unmanaged-workspaces.patch` to
  ignore workspace rules when `workspaces.enabled = false`). Declared profiles
  (`hyprmoncfg.profiles`, by EDID with SDR luminance defaults `0.2`/`80`) live
  in a read-only store dir; SUPER+P applies one via the launcher's `monitors`
  mode; a catch-all `monitor` rule covers unprofiled outputs. `dofile` of
  `hyprmoncfg-monitors.lua` is appended with `lib.mkAfter` and must stay last.
- **hyprtoolkit** (`hyprtoolkit.nix`): libadwaita dark on the darker palette, fg
  at 10/15 % made opaque, Adwaita Sans, Papirus-Dark, radii 9/12, accent
  `blue_5` (hyprtoolkit writes dark text on accents lighter than OkLab 0.5).
- **hyprlock**: talks to fprintd itself (`auth:fingerprint` when
  `services.fprintd`, PAM `fprintAuth` off). Screenshot blurred (`blur_passes =
  3`) at brightness 0.6, `contrast = 1` (`dark_5` fallback); `fadeIn` 600 ms,
  `fadeOut` off.
- **Locking & idle dim** (`hypridle.nix`, `quickshell/idle/`): 10 s before lock,
  hypridle calls `qs ipc -c shell call idle fade 10 0.4` (`cancel` on resume).
  Locking goes through `loginctl lock-session` → hypridle's `lock_cmd` (`lock`
  in its own `systemd-run --user --scope`, guarded by `flock` in
  `$XDG_RUNTIME_DIR` + `pidof`). Under a dim, `lock` calls `idle hold` and
  writes `$XDG_RUNTIME_DIR/hyprlock-dimmed.conf` with brightness `0.6 / (1 -
  darkness)`. `on_lock_cmd` (`idle locked`) drops the dim; `on_unlock_cmd` and
  `lock` exiting (`idle unlocked`) clear all. A crashed hyprlock restarts up to
  3 times (`allow_session_lock_restore`). Stale fades/holds lift after 10 s.
- **Screenshots** (`scripts/freeze-region.sh`, `swappy.nix`): freezes screen
  with `wayfreeze` while `slurp` selects; `copy` (SUPER+Q, control centre) sends
  PNG to `wl-copy`, `edit` (SUPER+SHIFT+Q) pipes uncompressed PPM into Swappy
  (`stay_focused` window rule, saves to `~/Pictures/screenshots`).

## The Quickshell shell (`hyprland/quickshell/`)

[Quickshell](https://quickshell.org) 0.3.2 with five patches in `patches/` (see
`TODO.md` `## Upstream`: `quickshell-image-data.patch`,
`quickshell-crash-relaunch.patch`, `quickshell-service-restart.patch`,
`quickshell-fileview-commit.patch`, `quickshell-colorquant-cancel.patch`).
`quickshell.service` restarts on `X-Restart-Triggers`, 1 s after a crash,
`StartLimitIntervalSec=0`, `MemoryMax=2G` (`MemorySwapMax=0`),
`QS_PIPEWIRE_IMMEDIATE_RECONNECT=1`. Quickshell's crash guard also re-execs in
place under the same pid (logging the core-dump child's pid).

Components: `bar/`, `center/`, `controls/`, `launcher/`, `notifications/`,
`osd/`, `power/`, `shortcuts/`, `tooltip/`, `weather/`, `idle/`, instantiated by
`shell.qml` once `qs list -p` shows no older instance on this display. Shared
primitives live in `common/`.

### Wiring

- **`Panels`**: single active panel name; nothing opens when `Screens.real` is
  empty (avoids `FALLBACK`). Global: `apps`, `clipboard`, `monitors`, `windows`,
  `nixpkgs`, `shortcuts`, `power`, `gallery` (qs-test). Per-screen:
  `center:DP-1`, `controls:DP-1`, `tray-menu:DP-1` (bare `center`/`controls`
  resolve to `Screens.focused`; `tray-menu` opens only from a tray press).
  Closes when its screen leaves `Screens.real`.
- **`Overlay` / `Popover` / `ClickAway`**: `Overlay` is a full-screen layer
  taking `Exclusive` keyboard focus only until focused, then `OnDemand` so
  clicking a window on another monitor transfers focus and closes the panel; it
  dims the screen at 60 % (`Theme.modalDim`) behind `card`. `Popover` adds
  fade/slide, emits `hidden`, and dims below the bar at 35 %
  (`Theme.popoverDim`, or the whole screen at 88 % `Theme.backdrop` when
  `backdrop: true`). `ClickAway` sits at `WlrLayer.Bottom` on every screen,
  masked unless a panel is open.
- **`Card`**: keeps keyboard-focused items in view across nested `Flickable`s
  and steps through `ListView` delegates by index (creating off-screen rows).
  Default `Card` (in an `Overlay` or `Popover`) uses `popoverBorder` and the
  base shadow; `popup: true` (banners, tray menus over the undimmed desktop)
  uses `popupBorder` + `spreadBy: 4`; `osd: true` uses `osdBg`/`osdBorder` with
  no shadow.
- **`Command` / `Deadline` / `Watcher` / `Detached` / `StateFile` / `Time` / `WheelSteps`**:
  - `Command`: `Process` with `Deadline` (default 10 s; 5 s shortcuts, 30 s
    curl, 120 s clipboard cache, 0 nixpkgs index); notifies on failure (or logs
    when `quiet`), escaping and trimming stderr to 1000 chars.
  - `Deadline`: stops a bare `Process` (SIGTERM, then SIGKILL after 2 s),
    restarted on each `started` signal. Required on every `Process` outside
    `Command` and `Watcher` (except `Net.qml`'s `portalNote`), enforced by
    `qs-design-lint`.
  - `Watcher`: long-lived process with `env --default-signal=PIPE` (Quickshell
    children inherit SIGPIPE ignored) and exponential backoff (5 s to 300 s,
    reset after 60 s uptime).
  - `Detached`: launches apps via `systemd-run --user --scope` with
    `QT_SCALE_FACTOR` cleared; notifies if the binary is not on `PATH`.
  - `StateFile`: delays `writeAdapter()` until initial load finishes (`ready`).
  - `Time`: 1 s `Timer` (`SystemClock` spins on repeated DST hours).
  - `WheelSteps`: accumulates touchpad partial deltas into 120-unit notches,
    resetting on direction change.
- **Nix inputs to QML** (`nix/` in the built store dir): `Colors` (`#aarrggbb`),
  `Hyprsplit.workspaces`, `Symbols` (MDI 7.4 paths from `scripts/symbols.tsv`).
  Tools are called by name from `PATH`; `quickshell.nix` installs what other
  features don't. `quickshell.scale` sets `QT_SCALE_FACTOR` on the service.

### QML conventions

- Comments: none by default, no headers, one line why. What a component does
  lives here, not in QML.
- Colours, fonts, radii, spacing, durations from `Theme`. A size one component
  owns stays in it.
- Shared pieces go to `common/` at about three uses; a widget used in one file
  is an inline `component`, unless the file does several jobs.
- Bindings over imperative code; handlers only react. Transient windows are
  created as they open (`LazyLoader`, `Variants` keyed by what they show), so
  each open starts fresh.
- Every panel through `Panels`; saved state through `StateFile`.
- Check behaviour against source (Quickshell, Qt, Hyprland), and test it in
  qs-test before it lands.
- An inline component or delegate sees the file's ids before its own
  properties: read those through its own id (`list.results`, `row.heading`).
- Cursors: a `MouseArea` always sets one, an arrow unless told; Qt takes the
  topmost. One laid over others (for the wheel) or beside a parent's
  `HoverHandler` needs `cursorShape: undefined`. Hand where a click acts,
  arrow where it does nothing or only dismisses, closed hand while dragging. A
  disabled `MouseArea` still sets its cursor, so name both. Tray icons keep the
  arrow (few act on a left click). `qt.quick.hover.cursor` logging names the
  winner.
- Hover: Qt 6 hovers one leaf item and its ancestors, never the siblings under
  it, and a press marks a `MouseArea` hovered outside that tracking, so nothing
  clears it. Never lay a hover-taking item over a `MouseArea` whose
  `containsMouse` you read: `TooltipArea` puts its `HoverHandler` on its owner
  for this.

### Gotchas, each found the hard way

- A `PopupWindow` lands off by its monitor's x × (`QT_SCALE_FACTOR` − 1) except
  at x 0: anything floating is its own layer (`PanelWindow`/`Overlay`) in that
  screen's coordinates.
- Qt's JS lacks some ES2019+, `Array.flatMap` among it: `map` and spread.
- PipeWire link state reads `Unlinked` and node `properties` `{}` until a
  `PwObjectTracker` holds them.
- Quickshell types only plain media classes; `Audio/Source/Virtual`,
  `Stream/Input/Video` are untyped (0), with no `audio` (no volume, mute): use
  `properties["media.class"]`. `preferredDefaultAudioSource` refuses them:
  `wpctl set-default`.
- An IPC function named `show` collides with `qs ipc`'s subcommand.
- `systemctl is-active` exits non-zero for every state but active: a `Process`
  reading stdout, not a `Command`.
- A bind dispatching `hl.dsp.global` runs again on release, along with anything
  else in it: a global gets a bind of its own.
- Hyprland reports no lock-key changes; its `input.keyboard.key` event comes
  before the keyboard's new state.
- Hyprland's `screencast` event fires for any capture (grim, the shell's own
  previews) and ends 500 ms after the last frame: it cannot tell a screen is
  shared.
- A script the shell kills leaves its pipeline running until the next write: a
  long-running reader is a process substitution the script kills on exit.
- qmllint is wrong about `Edges.Bottom` into an `Edges` property (disable pair
  `incompatible-type`) and `PanelWindow`'s `margins` (size the window instead);
  it types `QsWindow.window` as `QObject` (use `Window.height`).
- An item sized from its `Row`'s implicit width while a child's width is
  clamped by the item's settles at zero, silently: size from the children's
  implicit widths (`Button.contentWidth`).
- `visible` reads false under a hidden ancestor: test what makes it visible
  (`text !== ""`).
- `Theme`'s fonts are points, so `font.pixelSize` is −1: a line's height is a
  `FontMetrics.height`.
- Quickshell sorts `SystemTray.items` by category and id (`TrayOrder` keeps
  arrival order).
- `notify-send -i /file` arrives as `image://icon//file`; `Notifs.picture`
  reads it as the file.
- A `Binding` with `when: !area.pressed` leaks its value mid-drag: set what a
  press holds in `onPressed` (`Slider`'s range).
- Under a disabled ancestor a `MouseArea`'s `enabled` still reads true: set its
  cursor explicitly.
- A `ShellScreen` dangles while its monitor goes ("dangling screen object"): a
  per-screen window takes its name once, in `Component.onCompleted`.
- Past a couple of dozen windows on a workspace Hyprland tiles some to negative
  sizes, and capturing one gets the shell killed (`wl_shm_pool` "Invalid
  stride"): no `ScreencopyView` of those.
- An item destroyed mid-`grabToImage` crashes Qt's render thread
  (`QQuickItemGrabResult::render`): a copy goes only once its grab is back
  (`NotificationPopups`).
- `RectangularShadow` leaks an inner `ShaderEffect` per instance (Qt 6.11 and
  6.12, TODO.md): `Shadow` is a `ShaderEffect` on Qt's own shadow shader, whose
  `qrc:` file exists only once `QtQuick.Effects` is imported somewhere, so
  `Shadow` imports it itself.
- `ColorQuantizer` reads only local files (`QUrl::toLocalFile`), and an empty
  `source` keeps the last colours: `Media` downloads remote art first, and
  takes colours only for the file it asked about.
- Qt's pixmap cache keys a picture by URL, size, `fillMode` and the window's
  device pixel ratio: an `Image` kept to warm another's must match all of them
  (`Media`'s held cover).
- A QML `Timer` at interval 0 never fires: 1 is the next turn.
- A `ScriptModel` with `objectProp` keeps delegates whose key stays across
  rebuilds, but mis-diffs when rebuilt rows are new objects (`TODO.md`): rows a
  binding rebuilds must go through `common/keep.js` so unchanged rows keep object
  identity.
- A `Singleton` is created on first use, so an unread one's `IpcHandler` does
  not exist, and `qs ipc` says "Target not found." with exit 0.
- A value at the moment a state flips depends on binding order: derive it from
  what stays put.
- Switching `Layout.alignment` snaps: animate a `Layout.topMargin` bound to a
  property with a `Behavior`.
- A `ListView` row moving under a `displaced` transition keeps the place it
  aimed for when a row above changes height meanwhile: a list whose rows grow
  (the control centre's menus) has none.
- A `Behavior` whose duration follows the flag driving its value may start with
  the old duration: two `NumberAnimation`s from the flag's change handler.
- `Quickshell.Networking` exports `Network`, shadowing a singleton of that
  name: ours is `Net`. It picks its backend once, on first use (NetworkManager
  down then = no backend until restart; restarts later are handled).
- Quickshell asks NetworkManager for every access point at once and the system
  bus allows 128 pending replies: past ~128 networks the rest are missing
  (TODO.md; qs-test's bus raises the limit).
- Quickshell reads an MPRIS player the moment its name appears; properties set
  after are never read. Firefox drops `mpris:length` on a new track until a
  pause, so `Media.length` keeps the last one sent.
- hyprsunset's `temperature` getter keeps the last value through `identity`:
  the shell tracks night light itself.
- Bluetooth without an agent pairs only what needs no code; a failed `pair()`
  shows only as `pairing` ending without `paired`.
- An `Instantiator` over a plain array rebuilds every delegate on each change
  (a process killed and run again, a watcher's state lost): a `ScriptModel`.
- A notification replaced in place is soon gone, and calling it throws: compare
  it, never call it, once replaced.
- Under `follow_mouse = 1` a window takes the keyboard from an `OnDemand`
  layer as the pointer only crosses it (Hyprland's `mouseMoveUnified`): a
  layer that should keep it while the pointer strays (`TrayMenu`'s slack)
  takes the pointer there in its input region. Only `Exclusive` keeps it
  against clicks too.
- Qt opens a local file on the GUI thread, or with `asynchronous` on the
  engine's one pixmap reader thread, and a `ColorQuantizer` run holds a
  shared pool thread until it ends: a client's path (a FIFO, a hung mount)
  never reaches an `Image` or a quantizer, only a copy the shell made; a theme
  icon name with a slash is no icon.
- Quickshell emits `exited` before `runningChanged`: a process started again
  from its exit handler reads running throughout, so a binding on `running`
  never sees it end.
- A JsonAdapter property set in its singleton's `Component.onCompleted` fires
  no `adapterUpdated`, so it is never saved.
- NetworkManager's Update and AddConnection refuse a PSK outside 8–63 bytes
  (64 hex digits; SAE any), and Quickshell only logs it: Net checks before
  `connectWithPsk`, which takes only WPA and SAE networks.
- nmcli exits 143 itself on SIGTERM, a normal exit: a run its Deadline stopped
  is told by `expired`, not its exit status.
- V4 throws on `obj["__proto__"] = n`, and `constructor`, `toString` are
  there already: anything keyed by a client's string is a `Map`.

### Components: what the code does not say

- `launcher/`: one `LauncherWindow`, a `LauncherMode` per feature (`quickshell:launcher-<name>`): SUPER+D `apps`, SUPER+V `clipboard`, SUPER+P `monitors`, SUPER+Tab `windows`, SUPER+N `nixpkgs`. `search.js` scores substring, loose in-order letters, or ≥4-char 1-edit slip; only searched fields are bolded. Rebuilt rows under the same query keep selection by `key`.
  - `apps`: ranks ties by `AppUsage` (`log2(sum(2^weeks))`, never needs decaying; entries reading 0 after ~1 yr are pruned) and warms icons in `Papirus-Dark` on load.
  - `clipboard`: one `cliphist list` per open feeds both the rows and the background cache pass (thumbnails under 64 MiB / 50 MP, line/char counts); picking a clip decodes to a temp file before `wl-copy` so failures notify; an uninitialised DB ("store something first") is treated as empty.
  - `monitors`: lists `hyprmoncfg status`'s `recommended_profile` first, reloading 1 s after hotplug bursts.
  - `windows`: `ToplevelManager.toplevels` in Hyprland `focusHistoryID` order (focused window last) with live `ScreencopyView` previews once Hyprland reports positive size.
  - `nixpkgs`: searches locked `nixpkgs-unstable` (~130k packages; TSV built from `packages-info.nix`, linked into cache dir by `nixpkgs-index` on open; held as raw + lowered strings with line/name offsets in `Int32Array`s, indexed 20k lines/frame, ~80 MiB, freed + `gc()` 60 s after close; substring scan + rank-keyed memo, no slip pass).
- `nixpkgs-run`: builds `<attr>` from the locked source with a progress notification (`nixpkgs-progress.jq` over `--log-format internal-json`), then runs it in a transient `systemd-run --user` service (`ProtectSystem=strict`, `PrivateTmp=yes`, tmpfs `$HOME` and `$XDG_RUNTIME_DIR`, `PrivateDevices=yes`, nix daemon / D-Bus / podman / docker sockets inaccessible, PipeWire + X11 + GTK/fontconfig/icons bound in, Wayland via `security-context` socket so Hyprland hides capture/input protocols). Desktop-entry apps run directly; others in wezterm (held open on non-zero exit or <5 s runtime).
- `shortcuts/` (SUPER+?): `hyprctl binds -j` per open; folds numbered and directional binds, skips `XF86*`, balances up to 3 columns, opens once loaded.
- `tooltip/`: per-screen overlay (`WlrKeyboardFocus.None`), plain text capped at 34 em, 500 ms hover delay or immediate from a recent tooltip (GTK browse mode).
- `power/` (SUPER+X): five tiles with keycaps (pressed without Alt), Reload Hyprland, Restart to Firmware (when logind `CanRebootToFirmwareSetup` says `yes`/`challenge`); destructive/session actions take a second press within 5 s (ignoring auto-repeat).
- `bar/`: per screen. Distro logo (`Machine`), workspaces (`WorkspaceOwners` remembers connector names across unplugs for foreign `DP2-1` badges; `Bar.qml` refreshes workspaces/toplevels on `openwindow`/`renameworkspace` + 300 ms settle), clock (right-click toggles DND), `Tray` (first 3 icons + `+N`, expands on hover in `BarWindow`'s right-end parent zone, 600 ms linger; `TrayMenu` cascades with 1-row slack region around cards), `StatusButton` (right-aligned animated glyphs for `Privacy`, `Caffeine`, DND/bell, VPN, network, Bluetooth, muted mic, volume, battery; wheel steps volume).
- `Caffeine` (`controls/Caffeine.qml`, IPC `caffeine toggle|set|active`): starts/stops user unit `caffeine.service` (`systemd-inhibit --what=idle`), surviving shell restarts.
- `weather/`: MET Norway for `/etc/localtime`'s city via `zone.tab` (no IP lookup); cached in `weather.json` with `Expires` and `Last-Modified` (`If-Modified-Since`), refreshed every 30 min and after suspend gaps.
- `notifications/`: IPC `notifications toggleDnd|setDnd|dnd|count|clear|hidePopups`. `Notifs` keeps `NotifEntry`s 1 s past close for exit animations; popups on focused monitor (max 5; over fullscreen only critical). Dedupes by stack tag (`x-canonical-private-synchronous`, `x-dunst-stack-tag`), id, or same app/summary/body within 2 s. Floods past 30/s (critical counted separately) are dropped and summarized; text is truncated (`maxSummary` 500, `maxBody` 5000, `maxApp` 100); keeps 3/app, 100 total. Markup filtered by `markup.js`; sounds via `pw-play` (300 ms gap, 30 s max, client `sound-file` only if regular file ≤10 MB). `History` saves non-transient entries (7 days, `history.js`); client files are copied into cache (≤10 MB, 2 s timeout) and server-only `image://` pixmaps are grabbed off-screen in `PictureCopies` (1 px overlay on `Screens.real[0]`, moved rather than destroyed across hotplugs).
- `center/`: per screen (`center:DP-1`). `MediaCard`, per-app `NotificationGroup`s (order frozen while open; Clear slides visible groups and dismisses off-screen ones; Collapse All also closes `More`), ISO-week `Calendar` and `Forecast` when ≥24 em fits beside the 38 em list.
- `controls/` (SUPER+A): `Header` (battery pill or `Machine` + screenshot/lock/power), `Levels` (volume slider + Sound menu with `devices.js` symbols and `pwvucontrol`; backlight sliders via `Brightness`), `Pill` grid (`Controls.toggles`), one `Menu` slot per toggle row (swaps in place within a row, eases shut/open across rows; row order frozen while open; filter shown past 20 rows), `InUse` pills raising recording apps. Backends: `Net` (Wi-Fi/wired via `Quickshell.Networking`, hidden SSIDs via `nmcli connection add` + D-Bus `connectWithPsk`, VPNs via `nmcli`, captive portal card + DoT-relax Sign In via `nmcli device modify` / `reapply`), `BluetoothDevices` (pair+trust+connect, PIN devices open `bluetui`), `Volume`, `Microphone`, `NightLight` (`hyprsunset`), `Media` (1.5 s settle to ignore hover previews, 2 s hold on pause/stop, 2–3 player pin buttons + wheel cycle, OKLab 0.40/0.84 cover palette from cached art copy), `Power` (UPower), `Privacy` (active mic streams excluding `meters`/passive nodes, `Video/Source` without `device.api`, PipeWire or `/dev/video*` camera holders lasting 500 ms via `camera-users`).
- `osd/`: 1.5 s on focused monitor. `Watch` suppresses values within 500 ms of key/readiness change; `DeviceWatch` waits 400 ms before announcing a new default device. Brightness from `backlight-watch` (`udevadm monitor`); Caps Lock from keycode 66 release (`quickshell:caps-lock`) polling `hyprctl devices -j` at 0 and 150 ms; volume/brightness/mic keys also fire `quickshell:osd-{volume,brightness,microphone}`. Volume Up caps at 100 % without clamping levels already above it.

## Build, check, format

```bash
host=thonkpad

nixos-rebuild switch --flake ".#$host" --sudo     # as the user: root cannot read the checkout
nix build --no-link --print-out-paths ".#nixosConfigurations.$host.config.system.build.toplevel"
nix build --no-link --print-out-paths ".#nixosConfigurations.offlineInstaller-$host.config.system.build.isoImage"

nix flake check          # the checks below; skips aarch64-darwin unless --all-systems
nix fmt                  # nixfmt-tree; keep the tree clean
```

Always `--no-link`; never leave a `result` link in the tree.

Checks (`modules/flake/checks.nix`): `format` (`nixfmt --check` everywhere),
`eval` (Linux: every host's and installer's `toplevel.drvPath`). From
`quickshell.nix` (Linux):

- `qmllint`: `qs-lint` (`scripts/qs-lint.sh`) over every host's built shell,
  failing on any warning, unused imports too (`--json`, as text output drops
  some). It writes the
  `qmldir`s Quickshell makes for `qs.*` and mends Quickshell's type info
  (`_GlobalShortcuts`' missing `depends`, opaque stubs, unqualified
  `FileView.adapter` / `Bluetooth.defaultAdapter`, `DBusMenuHandle`'s base), so
  only `uncreatable-type` is off. Where qmllint is wrong:
  `// qmllint disable <category>` … `enable`. Then `qs-design-lint`
  (`scripts/qs-design-lint.sh`): non-Theme colours (literals, `Qt.rgba`, a
  `Qt.tint` of anything but Theme), typed radii, non-token durations and fonts,
  icon paths outside `Symbols`, symbols at sizes GNOME doesn't use (16, 24, 32,
  64, 128), shadows off a `Card`, hand-turned arrows instead of
  `ExpanderArrow.pointing`, an inline component name in two files or shadowing
  `common/`, `flatMap`, text ending in a full stop, an ellipsis on a settings
  item, a `MouseArea` naming no cursor, a `Process` with no `Deadline`, a plain
  space between number and unit, an animation with no easing, a `Text` bound to
  an outside string (an app's name, a title) without `textFormat` (markup could
  load a URL). Deliberate exceptions are listed in the script with why.
- `notification-markup`, `notification-history`, `launcher-search`, `names`,
  `sound-devices`, `keep`, `cover`, `wheel-steps`: `qmltestrunner` over
  `tests/tst_{markup,history,search,names,devices,keep,cover,wheel}.qml`, each with
  only its script beside it (`qmlTest`).
- `qs-test`: builds the package, so shellcheck runs over `scripts/qs-test.sh`.

## External consumers

The mac (separate nix-darwin flake) imports
`modules.homeManager.{wezterm,neovim,pi-agent}`. Keep them platform-neutral
(guard Linux-only packages) and expose what the mac sets as aspect options.

## Testing the Quickshell shell

Never test in the live session. `qs-test` (`scripts/qs-test.sh`, flake package
`qs-test`) runs the host's Hyprland and config, built from the checkout, nested
in a headless labwc, with its own D-Bus (session and system), `XDG_RUNTIME_DIR`
and PipeWire. Nothing reaches the live session.

- labwc lends Hyprland a GPU (Hyprland binds `xdg_wm_base` 6; sway and cage
  offer 5). libseat points at a seatd that doesn't exist, so Hyprland never asks
  logind for DRM; `HYPRLAND_NO_SD_*` keep it off the user's systemd.
- Config: the host's `hyprland.lua` less `hyprland.start` handlers and monitor
  rules, plus the test's headless monitors (ids from 0, as on the machine).
- Input: `qs-input` (`scripts/qs-input.c`), one virtual pointer and keyboard for
  the whole session over a socket (a device per call drops seat capabilities
  and loses events), with the host's keymap (`super+shift+plus` is SUPER+?).

Build once, set `QS_TEST_DIR` to your scratchpad:

```bash
export QS_TEST_DIR=<scratchpad>/qs-test
qst() { "$(nix build --no-link --print-out-paths "path:$PWD#qs-test")/bin/qs-test" "$@"; }

qst up                         # the checkout's Hyprland config and shell for this host (path:, so untracked files count)
qst ipc panels open apps       # qs ipc call, with a timeout
qst gallery                    # every common/ piece in every state (tests/Gallery.qml)
qst key super+d                # through Hyprland's bind and the shell's global shortcut
qst type fire
qst key ctrl+n Down Return     # one key per argument
qst hold p 1500                # held down, so the client repeats it
qst pointer 960 21             # absolute motion, layout coordinates (a warp may not hover)
qst click                      # left, where the pointer is; or `qst click right 1889 20`
qst click ControlsPanel:pill:wifi   # on the area named so ([WINDOW:]objectName, an enabled one first); `... 80 0` that far off it
qst area ControlsPanel:row:wg0 # where it is, as "x y"; a miss lists the names there
qst drag 1631 112 320 0 250    # press at x y, move dx dy over ms, release
qst wheel 3                    # notches, positive down
qst spin 5                     # five one-notch events at once, a wheel spun hard
qst layers                     # layer surfaces up, per monitor
qst shot apps                  # numbered PNG in $QS_TEST_DIR/shots, path printed
qst shot crop "360,330 600x260"
qst shot dp2 DP-2              # one monitor (the whole layout renders at the highest scale)
qst monitor add DP-2 2560x1440 1.25   # hotplug; `monitor remove|disable|enable DP-2`
qst monitors                   # Hyprland's, disabled too
qst focus DP-2
qst output 2560x1440 1.5       # the first monitor's mode
qst state                      # what the shell sees (JSON); `qst state '.popups | map(.screen)'`
qst wait '.panel == ""'        # until it holds (5 s, or `qst wait FILTER 10`), else fail printing the keys it reads
qst stays '.panel == "apps"' 2 # fail if it stops holding within 2 s
qst reset                      # monitors from QS_TEST_MONITORS, no windows, fresh qs without state
qst run                        # every case, sessions side by side (-j N), longest first
qst run chaos 'controls:VPN'   # a file, or its cases matching a regex
qst run --changed --fail-fast  # scenarios the checkout's changes reach
qst run --failed               # only the last run's failures; `--failed-first` all, those first
qst red [REV] controls:VPN     # those cases on REV's QML (HEAD) with the checkout's tests, in this session: each must fail
qst jobs [FILE[:REGEX]...]     # what a run would take, in order
qst timings                    # last run's slowest cases and phases
qst trace                      # this case's qst calls, by seconds into it
qst flood 3000 --urgency 2     # notifications over D-Bus (--apps N, --summary/--body LENGTH, --rate N)
qst tray                       # a tray item with nested submenus; `tray log`, `tray add first 4` (`tray add long 1 80`: a menu 80 entries long), `tray remove first`, `tray clear`
qst x notify-send -a Discord loft01 hello   # anything inside the session
qst pipewire restart           # or stop, start
qst backlight intel_backlight 40 [MAX]      # fake backlight; `NAME remove`
qst camera open zoom [video1]  # `close zoom`, `add video1 [locked]`, `unlock video1`, `remove video0`
qst network wifi add Cafe 40 open # the fake NetworkManager: wifi add SSID [STRENGTH] [SECURITY] [PASSWORD], wifi remove|hide|strength|clear,
                               # wifi many 300 [PREFIX], wifi json JSON, device add|remove NAME [wifi|ethernet], cable NAME on|off,
                               # profile wifi|ethernet|wireguard|vpn NAME [SSID PSK], vpn NAME ok|fail|secrets, up NAME,
                               # connectivity none|portal|limited|full, switch on|off, delay MS, lag MS (a new profile offered that late), dump, stop|start|restart, kill (mid-call, back fresh)
qst battery 15 discharging 1800             # PERCENT [charging|discharging|full|pending [SECONDS]], or remove
qst bluetooth add 11:22:33:44:55:01 Headset audio-headset ok paired connected 70   # behaviour ok, pin, fail, slow (a connect taking 1.5 s) or crowded; `bluetooth kill` mid-call
qst player add spotify Spotify Playing [ART] [JSON]   # MPRIS, ART a file or a URL, JSON more of tests/mpris.py's parameters; status NAME STATE, track NAME TITLE [ARTIST], remove NAME, clear
qst upower stop                # or start; `logind stop|start [ANSWER]`, `wireplumber stop|start` (PipeWire stays up)
qst hole org.bluez system      # a name held by something that takes every call and answers none; `hole NAME off`
qst kill SEGV                  # a crash, waiting for Quickshell's relaunch in place; `kill` (KILL) takes the helpers too, then `qst restart`
QS_TEST_CLOCK=1 qst case "…"   # the shell on libfaketime (and the system malloc: jemalloc deadlocks under it)
qst clock +8h                  # its clock that far from the machine's; `clock -1h`, `clock at "2027-03-28 00:59:50 UTC"`
qst suspend +8h [SECONDS]      # the shell and its helpers frozen SECONDS (1.1) while its clock moves on 8 h: a suspend as it lives one
QS_TEST_DISK=256k qst case "…" # its state and cache on tmpfs that small, in a mount namespace of its own
qst disk fill                  # those filled to the last byte; `disk free`, `disk CMD…` run where the shell sees them
qst fuzz 400 [SEED]            # random panels, keys, clicks, wheel, notifications, idle calls, hotplugs; invariants 130 ms after each; prints its seed
qst sync                       # copy edited QML in, restart qs, print warnings
qst problems                   # warnings less tests/known-warnings and this case's expects
qst census                     # what the probe finds wrong on screen
qst areas [REGEX]              # mouse areas: x, y, label, enabled, clicks, hand
qst cursor 960 21 [hand]       # the cursor Qt sets there
qst cursors [WINDOW]           # every clickable area asks for a hand
qst motion start               # record items per frame; `motion stop` fails on a jump
qst fail cliphist exit         # or crash, missing, garbage, hang, slow (3 s), truncated, huge (20 MB more), lie (then exit 1), 'say=[]'; `fail cliphist off`
qst fail hyprctl hang 'binds*' # only the calls whose arguments match the glob, the rest as before
qst expect [--may] 'hyprmoncfg'   # this case must (or may) log a warning matching it
qst actions                    # what the session tried to run on the machine
qst lint                       # the qmllint check on the checkout
qst down                       # kill and delete the session(s) and the test shell's state
```

### The session's fakes

- `systemctl`, `loginctl`, `pw-play`, `xdg-open`, `nixpkgs-run`, `brightnessctl`, `curl`, `nixpkgs-index`
  and `hyprmoncfg` log to `qst actions` (`hyprmoncfg status` answers
  `tests/hyprmoncfg/status.json`, the desktop's profiles from
  `hosts/desktop/monitors.nix`, copied into `$QS_TEST_DIR/cfg/hyprmoncfg/profiles`). `curl`
  answers MET Norway with twelve hours from now, expiring in an hour and
  unmodified to If-Modified-Since (each case drops the cached forecast);
  `nixpkgs-index` writes a handful of packages once per session. No case
  reaches the network.
  `systemd-run --scope` logs and runs in the session (only logs while
  `$QS_TEST_DIR/no-launch` exists, as during `fuzz`). `hyprctl` is the test
  Hyprland's, `hl.dsp.exit()` only logged. cliphist has a database of the
  session's own, none at the start of a case, never the user's clips.
  `systemctl --user start|stop|is-active` keeps state in `$QS_TEST_DIR/units`.
- Config dir: the user's, symlinked, except `hypr/` and `hyprmoncfg/`.
- qs at `QT_SCALE_FACTOR` 1 unless `QS_TEST_SCALE`, with `TZDIR` (Qt needs it
  on NixOS), `QS_PIPEWIRE_IMMEDIATE_RECONNECT` as the unit, and its state and
  cache in `$QS_TEST_DIR/state` and `cache` (a case may lock them; reset
  unlocks and empties them). `TZ`, `LC_ALL` set on `qst case` reach it.
  Everything it starts carries `QS_TEST_SHELL=$QS_TEST_DIR`, by which a case
  counts its watchers and `stop_qs` kills what outlived the group (a crash
  reporter, helpers left by a relaunch). `bar fakeOutputs 1000` fakes 1000 outputs; `realVolume` drops them;
  `probe chain FIRST THEN` runs THEN from FIRST's exit in one `Command`,
  `probe launch PROGRAM` launches as the shell does (the probe's IPC, not
  the live shell's).
- System bus: python-dbusmock templates via `qs-dbusmock`, fresh per case:
  NetworkManager (`tests/networkmanager.py`; wired + wg0 up, three networks,
  unless `QS_TEST_NETWORK=none`; a hidden profile is there on every card and
  probed for, failing as not found, as NetworkManager's; Update and
  AddConnection refuse a WPA key as its `verify_secrets` does: 8–63 bytes or
  64 hex digits, SAE any), UPower (`tests/upower.py`; battery 76 %
  discharging), BlueZ (`tests/bluez.py`; an adapter, unless
  `QS_TEST_BLUETOOTH=none`), logind (`tests/logind.py`; only
  `CanRebootToFirmwareSetup`, yes). `nmcli` is real except `connection up`, which asks
  the fake (libnm won't register an agent with a non-root NetworkManager), and
  `device modify|reapply`, only logged.
- MPRIS players (`tests/mpris.py`) on the session bus, one mock each, named
  as they start.
- PipeWire on `tests/pipewire.conf`, WirePlumber on `tests/wireplumber.conf`:
  null outputs Speakers (default, 64 %), Headphones, HDMI / DisplayPort; test-tone
  mics Microphone (default) and Headset Microphone; a virtual Noise Cancelling
  source. A `pw-cli create-node` node gets no ports, so never becomes default; to
  take the default away, destroy a test mic (`pw-cli destroy test-headset-mic`).
- `backlight-watch` and `camera-users` are real, on `$QS_TEST_DIR/backlight` and
  `$QS_TEST_DIR/dev`; `udevadm monitor` replays what `qst backlight` appends.
  The brightness keys run the host's brightnessctl, which cannot write the
  real backlight's sysfs and asks the mock logind, which has no
  `SetBrightness`, so they change nothing: drive `quickshell:osd-brightness`
  and `qst backlight` instead.
  The volume keys reach the session's PipeWire.
- hyprsunset runs in the session.

### Session notes

- `sync` copies files and restarts qs (a hot reload keeps inline components'
  old types); it and `restart` return once the bars are up, as the shell makes
  its windows only after `qs list`. `reset` does not re-copy. A palette, `Symbols` or Hyprland config
  change needs `down` and `up` (they live in the built `nix/`).
- `run` copies the working tree per case: to test a commit while editing, use
  a `git worktree` with `QS_TEST_REPO` pointing at it.
- One `qst` at a time per `QS_TEST_DIR` (`run` holds a lock). `run -j N` uses `$QS_TEST_DIR/w1…wN`,
  kept up for the next run; `down` them, or leftover sessions exhaust
  Xwayland's 33 displays and Hyprland dies with "CBackend::create() failed".
- Each window in the copy gets a `ProbeWindow` (`tests/ProbeWindow.qml`) naming
  its file; the probe labels items `File/Type`.
- Never `pgrep -f <pattern> | xargs kill`: the pattern matches your own shell.
  `down` finds processes by runtime dir and D-Bus address; `stop_qs` kills qs's
  process group (its inotify watchers outlive it otherwise). A pid from a file
  is signalled only while `/proc/PID/environ` carries this session's
  `XDG_RUNTIME_DIR`, and `up` after a session whose Hyprland died sweeps what
  is left of it as `down` does.
- The session bus starts with the session's environment, never the live
  display, signature or buses; once Hyprland is up, `up` hands it Hyprland's
  display and signature (`dbus-update-activation-environment`, never
  `--systemd`), so the portals, gvfs and dconf it activates reach the test
  compositor. They run without PipeWire realtime (`PIPEWIRE_CONFIG_DIR` with
  `module.rt = false`): the portal asks its own Realtime interface as it
  reconnects after each reset, and stalled 25 s per call.
- `reset` clears qs-input's locked modifiers, so a Caps Lock never carries
  into the next case; a session up from before a harness change to qs-input
  needs `down`.
- Each `qst` is a `writeShellApplication` whose PATH puts real tools ahead;
  `enter` puts the session's `bin/` back in front.
- Shots: the cursor a surface asked for shows only after the pointer moves over
  it once mapped; thin grey lines are headless-output artifacts. Animation:
  `qst motion`, or background `qst x grim -s 0.25` ~35 ms apart and `md5sum`.
- `notify-send -A` waits: background it. Tray menus close on a click elsewhere,
  their icon, or Escape.
- `QS_TEST_COLD=1 qst case` resets without the probe, whose read creates every
  singleton: a case of what a shell nobody has looked at does.

### State and scenarios

`qst state` is `tests/Probe.qml` (IPC target `probe`, only in the session's
copy; a snapshot reads it over `probe.sock` with curl, a third of a `qs ipc`
process's cost, until the socket is up): panel, screens and monitors, workspaces, windows, popups, notification
history (with `body`), DND and `dndFlips`, volume, microphone, OSD, brightness,
caps, privacy, the status button's glyphs (and `opaque`, those drawn whole),
`notificationPictures` (images loaded in the popups and the center), `clocks` (screens whose clock shows its center open),
controls and its backends, tray, tray menu, the focused
control (`focused`, its row's `focusedTitle`) and `ring`, `hovered` (pieces lit by the pointer), tooltip, sliders,
launcher `results` and `selected` (by key), `weather`, `center` (groups with `y`, `slid`) and `centerMore`,
`machine`, `field`, `problems`, `layers`, `hypr`. A field a
test needs goes in the probe, read through the shell's own singletons.

Every snapshot also checks the whole shell:

- `problems` (the census): text with no room, a one-line label broken over
  lines, lines past their box or cut by a clip (a list's past its view and
  content), or under 8 pt, contrast below 3:1
  (Theme's faint colour and fading text aside), colours and radii not Theme's
  (the media card's `Media.tint` counts as Theme's; a running `Behavior on
  color` is held to its target),
  images without source, failing or loading past 5 s, a disabled area setting a
  hand, a card off its window, text over text, `undefined`, `NaN`,
  `[object` or `Invalid Date` in a label, a window that is not a layer surface.
- `invariants` (`tests/invariants.jq`): the open panel is one the shell has,
  on a screen that is there, with its layer on that screen (the shortcuts may
  wait up to 5 s for Hyprland's binds), and vice versa, one layer per panel;
  every screen one bar, click-away and notifications layer; the dim on every
  screen or none; a tooltip layer exactly while a tooltip shows; the shell's
  screens Hyprland's enabled monitors by name and id; nothing on `FALLBACK`,
  popups only on real screens and five at most, three per app past the popped
  up, history within 100; the status button's cup, bell, Do Not Disturb and
  microphone as their backends say, the clocks pressed as the center open,
  no slider without a value; a probe answer within 2 s, a countdown never
  going back up.

`wait`/`stays` fail on a problem lasting 500 ms (a transition passes through
some), and at once on the countdown. A case fails on any warning qs logs, less
`tests/known-warnings` (regex, tab, why) and its own `expect`s; on qs peaking
past `QS_TEST_PEAK` MiB (1024, `VmHWM`); on two of a watcher (`camera-users`,
`nmcli monitor`, backlight-watch's `udevadm`) at once; on qs gone unless the
case killed it (`qst kill`); on an `IpcHandler` in the source that isn't
registered. An empty `expect` or known-warnings line is refused (it would allow
every line), and so is a pattern grep cannot read or one matching an empty
line; a failed filter fails `problems` rather than hiding every warning. A
whole green `run` names the known warnings no case met, which can go.

`tests/scenarios/*.sh` run under `set -euo pipefail` with `qst` on PATH. Each
`qst case "what should happen"` resets; a file sets `QS_TEST_MONITORS`; lines
before the first case are shared helpers; no case may use what an earlier one
set. Assert with `wait`/`stays`, never `sleep` (`run` refuses one without
`# sleep: why`). A case timing against the machine says `# alone: why` and runs
with nothing beside it. `--changed` maps changed files to scenarios
(`changed_scenarios` in `qs-test.sh`): a `common/` type through the files that
use it, the probe alone to all, all for an unknown file.

A failing case prints the line it failed at, its last `qst` calls
(`qst trace`) and, for a `wait`/`stays`, only the state's keys its filter reads;
the whole state is in `$QS_TEST_DIR/failed-state.json`, the run's output in
`~/.local/state/qs-test/last-run.log`. Click areas by name, not by a scenario's
own `qst areas` filter: a missing name then says what is there.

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

Behaviour that broke once gets a case; check it fails without the fix:
`qst red` (only QML; a fix elsewhere needs a `git worktree` and `QS_TEST_REPO`).

What Hyprland does that tests run into:

- With no monitor on, Hyprland adds a headless `FALLBACK`; Quickshell lists it.
- Removing any monitor focuses the first.
- A connector gets back its last id unless taken, else the lowest free one,
  kept from then on; `reset` holds ids with placeholders to give 0, 1, … back.
- A monitor rule without `disabled = false` leaves a disabled monitor off;
  qs-test writes it in every rule.
- Going to and from no output, Qt warns "Layershell screen does not correspond
  to a real screen"; `problems` drops those right after "creating placeholder
  screen".
- In jq a pipe binds looser than `==` and a comma looser still:
  `(.popups | map(.screen)) == [...]`, `[(a | max), (b | max)]`.

## Sharp edges

- **`skinke.net` resolves through the `wg0` NetworkManager profile**, which
  this flake does not own: `ipv4.dns 10.0.0.1` and route-only `~skinke.net`,
  hand-made in `/etc/NetworkManager/system-connections`. `nmcli connection
  modify` only edits the keyfile: `nmcli connection up wg0` (or
  `nmcli device reapply wg0`) to reach resolved. Tunnel down, `~.` answers from
  public DNS silently.
- **Hosts**: each is a directory; `imports.nix` declares it and its aspects,
  siblings add to `"nixosConfigurations/<name>"`, `home.nix`/`monitors.nix` to
  `…/home`. Hardware stays per host (`hardware.nix`) even when repeated. Both
  homes import `homelab`.
  - `thonkpad`: `base workstation gaming`; Intel laptop, `thermald`, TLP
    thresholds, UPower, i915 in the initrd, Bluetooth off at boot, suspend
    after 15 min idle, three-finger workspace swipe (round the monitor's own), disko (ext4, LVM off), `treefmt`; for Chromecast 5353 and, for 10 s, the
    port an outgoing mDNS or SSDP query left from (nftables set `discovery`).
  - `desktop`: `base workstation gaming moonshine`; AMD, RX 6700 XT (amdgpu in
    the initrd), ZSA udev rules, direct scanout for fullscreen games, VRR off (fullscreen apps flickered under it), disko (ext4, LVM off), hyprmoncfg profiles `default`/`left-only`/`right-only`,
    nix-index, startup apps pinned to monitors, `quickshell.scale = 1.2`.
- **Profiles**: `base` (nixos: `boot doas documentation git home-manager
  journald locale network neovim nix nixpkgs oomd packages podman
  unstable-nixpkgs users`; HM: `documentation git pi-agent ssh tmux users
  xdg-user-dirs zsh`), `workstation`
  (nixos: `display-manager fonts gtk hyprland nautilus plymouth sound`; HM:
  `bluetooth cursor desktop-apps gtk hyprland nautilus neovim qt wezterm`). The NixOS half pulls in
  the HM half.
- **Theme** (`modules/theme/`): `palette.nix` declares `palettes`; `fonts`
  nixos, `gtk` both, `cursor` and `qt` HM. GTK4 recoloured through libadwaita's
  `:root` variables (dark only), GTK3 through adw-gtk3's `@define-color`, both
  in the user `gtk.css`; Qt's adwaita-dark keeps its own.
