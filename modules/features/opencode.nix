{ inputs, ... }:
{
  flake.modules.homeManager.opencode =
    {
      pkgs,
      lib,
      modulesPath,
      ...
    }:
    let
      # the mac has no unstable overlay
      unstablePkgs =
        pkgs.unstable or (import inputs.nixpkgs-unstable {
          inherit (pkgs.stdenv.hostPlatform) system;
          config.allowUnfree = true;
        });
      # drop when github:nix-community/home-manager/release-26.11 ships OpenCode 2's programs.opencode
      opencodeModule =
        args@{
          config,
          pkgs,
          lib,
          ...
        }:
        let
          hmUnstableLib = import "${inputs.home-manager-unstable}/modules/lib" { inherit lib; };
        in
        import "${inputs.home-manager-unstable}/modules/programs/opencode.nix" (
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
      disabledModules = [ "${modulesPath}/programs/opencode.nix" ];
      imports = [ opencodeModule ];

      programs.opencode = {
        enable = true;
        package = unstablePkgs.opencode;
        mutableSettings = true;
        validateFiles = {
          config = true;
          cli = true;
        };

        extraPackages = [
          pkgs.git
          pkgs.nodejs
          unstablePkgs.claude-code
          pkgs.ripgrep
          pkgs.fd
          (pkgs.python3.withPackages (ps: [ ps.pyyaml ]))
          pkgs.yq-go
          pkgs.dnsutils
          pkgs.file
          pkgs.openssl
          pkgs.unzip
          pkgs.xxd
        ];

        context = ./pi-agent/APPEND_SYSTEM.md;
        skills = {
          commit-style = ./pi-agent/skills/commit-style;
          design-board = ./pi-agent/skills/design-board;
        };

        settings = {
          model = lib.mkDefault "anthropic/claude-opus-5-5";
          agents = {
            build.model = lib.mkDefault "anthropic/claude-opus-5-5#high";
            plan.model = lib.mkDefault "anthropic/claude-opus-5-5#high";
          };
          update = "disable";
          warming = true;
          experimental.todo = true;
          # nixpkgs' opencode-claude-auth is 0.7.3 (V1 only); 3.0.1 targets OpenCode 2
          plugins = [ "opencode-claude-auth@3.0.1" ];
          providers.opencode-go.models."deepseek-v4.1-flash".body = {
            temperature = 1.0;
            top_p = 0.95;
          };
        };

        cli = {
          theme = {
            name = "system";
            mode = "dark";
          };
          highlights = false;
          session = {
            thinking = "hide";
            scrollbar = false;
          };
          terminal.copy = "select";
          attention = {
            notifications = true;
            sound = false;
          };
          mini = {
            thinking = "hide";
            tools = "show";
            shell_output = "hide";
            turn_summary = "show";
            footer = "show";
            splash = "hide";
            replay = true;
          };
          keybinds = {
            # mirror Pi's bindings without clashing with tmux (C-b) or OpenCode's leader (C-x)
            "variant.cycle" = "shift+tab";
            "agent.cycle" = "<leader>a";
            "session.toggle.thinking" = "ctrl+t";
            "model.list" = "ctrl+l,<leader>m";
            "model.cycle_recent" = "ctrl+p,f2";
            "model.cycle_recent_reverse" = "ctrl+shift+p,shift+f2";
            "command.palette.show" = "<leader>p";
            "session.verbosity.cycle" = "ctrl+o";
            "open.menu" = "<leader>o";
            "prompt.editor" = "ctrl+g,<leader>e";
            "terminal.suspend" = "ctrl+z";
            "input.newline" = "shift+return,ctrl+return,ctrl+j";
            "prompt.queue" = "alt+return,<leader>return";
            "session.queued_prompts" = "alt+up,<leader>q";
            "session.tab.next" = "ctrl+tab";
            "session.tab.previous" = "ctrl+shift+tab";
            "session.first" = "ctrl+home,home,alt+home";
            "session.last" = "ctrl+end,end";
            "session.message.user.previous" = "ctrl+up,ctrl+shift+up";
            "session.message.user.next" = "ctrl+down,ctrl+shift+down";
            "session.timeline" = "<leader>t,<leader>g";
            "session.fork" = "<leader>f";
            "terminal.toggle" = "<leader>`";
            "session.aside" = "<leader>?";
            "server.pair" = "<leader>P";
          };
        };
      };

      # lets OpenCode's built-in claude-agent provider find the Nix-packaged claude CLI
      home.sessionVariables.OPENCODE_CLAUDE_PATH = lib.getExe unstablePkgs.claude-code;
    };
}
