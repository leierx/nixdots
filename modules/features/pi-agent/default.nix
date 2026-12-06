{ inputs, ... }:
{
  flake.modules.homeManager.pi-agent =
    {
      config,
      pkgs,
      lib,
      modulesPath,
      ...
    }:
    let
      cfgDir = config.programs.pi-coding-agent.configDir;
      # the mac has no unstable overlay
      unstablePkgs =
        pkgs.unstable or (import inputs.nixpkgs-unstable {
          inherit (pkgs.stdenv.hostPlatform) system;
          config.allowUnfree = true;
        });
      # drop when github:nix-community/home-manager/release-26.11 ships programs.pi-coding-agent
      piCodingAgentModule =
        args@{
          config,
          pkgs,
          lib,
          ...
        }:
        let
          hmUnstableLib = import "${inputs.home-manager-unstable}/modules/lib" { inherit lib; };
        in
        import "${inputs.home-manager-unstable}/modules/programs/pi-coding-agent.nix" (
          args
          // {
            lib = lib.extend (
              _: super: {
                hm = super.hm // hmUnstableLib;
                maintainers = super.maintainers // hmUnstableLib.maintainers;
              }
            );
          }
        );
    in
    {
      imports = lib.optional (
        !builtins.pathExists "${modulesPath}/programs/pi-coding-agent.nix"
      ) piCodingAgentModule;

      programs.pi-coding-agent = {
        enable = true;
        package = unstablePkgs.pi-coding-agent;
        # suffixed so a project shell's git and node win; nixpkgs' wrapper already prefixes rg and fd
        extraPackages = [
          pkgs.git
          pkgs.nodejs
          unstablePkgs.claude-code
          (pkgs.python3.withPackages (ps: [ ps.pyyaml ]))
          pkgs.jq
          pkgs.yq-go
          pkgs.bind.dnsutils
          pkgs.file
          pkgs.openssl
          pkgs.unzip
          pkgs.xxd
        ]
        ++ lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.wl-clipboard;
        context = ./AGENTS.md;
        mutableSettings = true;

        settings = {
          "$schema" = "https://pi.dev/schemas/settings.schema.json";
          defaultProvider = lib.mkDefault "claude-bridge";
          defaultModel = lib.mkDefault "claude-opus-5-5";
          defaultThinkingLevel = lib.mkDefault "high";
          collapseChangelog = true;
          quietStartup = "header";
          hideThinkingBlock = true;
          # 1M context window: compact around ~300k instead of ~984k
          compaction.modelOverrides."claude-bridge/claude-opus-5-5".reserveTokens = 700000;

          npmCommand = [ (lib.getExe' pkgs.nodejs "npm") ];

          extensions = [ "-builtin:llama.cpp" ];

          defaultTools = [
            "+grep"
            "+find"
            "+ls"
            "+codemode"
            "+tool_search"
          ];

          packages = [
            "npm:@tintinweb/pi-subagents@0.26.3"
            "npm:@juicesharp/rpiv-ask-user-question@2.16.0"
            "npm:@juicesharp/rpiv-todo@2.16.0"
            # fork for provider.waitForUsageReset until elidickinson/pi-claude-bridge#289 is released
            "git:github.com/leierx/pi-claude-bridge@48f2f94a780df4bec9712e9ebb0bd5ddc65601f8"
          ];
        };

        # wezterm takes ctrl+- for the font size; alt+z is pi's own WSL default
        keybindings."tui.editor.undo" = [
          "ctrl+-"
          "alt+z"
        ];
      };

      home.sessionVariables = {
        PI_CLIPBOARD_OSC52 = "1";
        # default 2 can deadlock when parallel in-process subagents use codemode
        PI_CODEMODE_MAX_WORKERS = "4";
      };

      # default ctrl+] is unreachable on Norwegian layout (AltGr+9)
      xdg.configFile."rpiv-ask-user-question/config.json".text = builtins.toJSON {
        collapseKey = "alt+o";
      };

      home.file = lib.mkMerge [
        {
          "${cfgDir}/skills/commit-style/SKILL.md".source = ./skills/commit-style/SKILL.md;

          "${cfgDir}/skills/design-board".source = ./skills/design-board;

          "${cfgDir}/skills/nixos-release-upgrade/SKILL.md".source = ./skills/nixos-release-upgrade/SKILL.md;

          "${cfgDir}/prompts/obvious.md".source = ./prompts/obvious.md;

          "${cfgDir}/claude-bridge.json".text = builtins.toJSON {
            provider.pathToClaudeCodeExecutable = lib.getExe unstablePkgs.claude-code;
            provider.waitForUsageReset = true;
          };

          # keep ~5k-token SubagentWorkflow docs out of context until tool_search loads it
          "${cfgDir}/subagents.json".text = builtins.toJSON {
            workflowToolExposure = "deferred";
          };

          "${cfgDir}/extensions/bell.ts".source = ./extensions/bell.ts;
        }
        (lib.mkIf config.programs.tmux.enable {
          "${cfgDir}/extensions/tmux-session.ts".source = pkgs.replaceVars ./extensions/tmux-session.ts {
            tmux = lib.getExe config.programs.tmux.package;
          };
        })
      ];
    };
}
