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
          pkgs.yq-go
          pkgs.dnsutils
          pkgs.file
          pkgs.openssl
          pkgs.unzip
          pkgs.xxd
        ];
        appendSystem = ./APPEND_SYSTEM.md;
        mutableSettings = true;

        settings = {
          "$schema" = "https://pi.dev/schemas/settings.schema.json";
          defaultProvider = lib.mkDefault "claude-bridge";
          defaultModel = lib.mkDefault "claude-opus-5-5";
          defaultThinkingLevel = lib.mkDefault "high";
          collapseChangelog = true;
          quietStartup = "header";
          hideThinkingBlock = true;
          modelThinkingLevels."github-copilot/claude-opus-5.5" = "high";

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
            "npm:@tintinweb/pi-tasks@0.9.1"
            # its skill orders the model to ask before every consequential step, against APPEND_SYSTEM.md
            {
              source = "npm:pi-ask-user@0.17.2";
              skills = [ ];
            }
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

      home.sessionVariables.PI_CLIPBOARD_OSC52 = "1";

      home.file = {
        "${cfgDir}/skills/commit-style/SKILL.md".source = ./skills/commit-style/SKILL.md;

        "${cfgDir}/skills/design-board".source = ./skills/design-board;

        "${cfgDir}/claude-bridge.json".text = builtins.toJSON {
          provider.pathToClaudeCodeExecutable = lib.getExe unstablePkgs.claude-code;
          provider.waitForUsageReset = true;
        };

        # task files under the agent dir, not in each repository's .pi/tasks
        "${cfgDir}/tasks-config.json".text = builtins.toJSON { taskScope = "session-global"; };

        "${cfgDir}/extensions/bell.ts".source = ./extensions/bell.ts;

        "${cfgDir}/extensions/tmux-session.ts".source = pkgs.replaceVars ./extensions/tmux-session.ts {
          tmux = lib.getExe config.programs.tmux.package;
        };
      };
    };
}
