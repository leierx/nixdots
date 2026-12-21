# AGENTS.md

Technical reference for agents. User-facing quickstart: [README.md](./README.md).
Quickshell visual design standard: [`quickshell/STYLE.md`](./modules/features/hyprland/quickshell/STYLE.md) (new widgets start at "Start here").
Quickshell QML conventions, wiring, gotchas and `qs-test`: [`quickshell/HACKING.md`](./modules/features/hyprland/quickshell/HACKING.md).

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
| `boot.nix` | nixos | `boot` | GRUB on EFI (themed) |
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
(Big Picture `-tenfoot` froze the stream). For virtual pads, udev assigns
`/dev/uhid` and `/dev/uinput` to the `moonshine` group instead of adding the
login user to `input`. The service runs in `moonshine`, the group its
sleep-inhibit polkit rule allows, so `moonshine healthcheck` from a terminal
fails that check while the service passes it. A desktop Steam is shut down first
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
yq-go, dig, `file`, openssl, unzip, xxd, `android-tools`) on pi's PATH only (nixpkgs' wrapper
already prefixes `rg` and `fd`). Sets `PI_CLIPBOARD_OSC52=1`,
`PI_CODEMODE_MAX_WORKERS=4`, and `~/.config/rpiv-ask-user-question/config.json`
(`collapseKey = "alt+o"`, since `ctrl+]` is `AltGr+9` on `no`). Writes into
`config.programs.pi-coding-agent.configDir` (`~/.pi/agent`): `settings.json`
(`mutableSettings = true`; `mkDefault`s for `github-copilot`'s `gemini-4-neon`
at `high`, 700k compaction reserve for `claude-bridge/claude-opus-5-5` on 1M
context), `keybindings.json` (undo on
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

[Quickshell](https://quickshell.org) 0.3.2 with nine patches in `patches/` (see
`TODO.md` `## Upstream`). `quickshell.service` restarts on `X-Restart-Triggers`,
1 s after a crash (`StartLimitIntervalSec=0`, `MemoryMax=2G`,
`MemorySwapMax=0`, `QS_PIPEWIRE_IMMEDIATE_RECONNECT=1`, `QT_SCALE_FACTOR` from
`quickshell.scale`), and Quickshell's crash guard also re-execs in place under
the same pid.

Components: `bar/`, `center/`, `controls/`, `launcher/`, `notifications/`,
`osd/`, `power/`, `shortcuts/`, `tooltip/`, `weather/`, `idle/`, instantiated by
`shell.qml` once `qs list -p` shows no older instance on this display. Shared
primitives live in `common/`; build-generated singletons (`Colors`, `Hyprsplit`,
`Symbols`) in `nix/`.

- **Visual design, tokens, pieces and surfaces**:
  [`modules/features/hyprland/quickshell/STYLE.md`](./modules/features/hyprland/quickshell/STYLE.md).
- **Wiring primitives, QML conventions, subsystem gotchas, component internals and `qs-test`**:
  [`modules/features/hyprland/quickshell/HACKING.md`](./modules/features/hyprland/quickshell/HACKING.md). Never test in the live session; use `qs-test`.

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
`eval` (Linux: `toplevel.drvPath` for hosts, `isoImage.drvPath` for installers). From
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
  item, a `MouseArea` naming no cursor, a `Process` with no positive `timeout`, a plain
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
