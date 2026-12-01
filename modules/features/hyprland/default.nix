root@{ inputs, lib, ... }:
let
  adw = root.config.palettes.adwaita_darker;
  hex = lib.removePrefix "#";
in
{
  flake.modules.nixos.hyprland =
    { pkgs, ... }:
    {
      programs.hyprland = {
        enable = true;
        package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
        portalPackage =
          inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
      };

      # graphical-desktop's default, ~700 MB of voices for text-to-speech nothing here uses
      services.speechd.enable = false;

      nix.settings = {
        substituters = [ "https://hyprland.cachix.org" ];
        trusted-public-keys = [ "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=" ];
      };

      # hyprlock reads fprintd itself; pam_fprintd would block the password
      security.pam.services.hyprlock.fprintAuth = false;
    };

  flake.modules.homeManager.hyprland =
    {
      config,
      pkgs,
      osConfig,
      lib,
      ...
    }:
    {
      home.packages = [ pkgs.wl-clipboard ];

      # session services run under Hyprland only
      wayland.systemd.target = "hyprland-session.target";

      # Hyprland ends the session only on a clean exit; after a crash its services looped on no compositor into the next login, on the dead one's environment.
      systemd.user.services.hyprland-watch = {
        Unit = {
          Description = "End the session's services when Hyprland dies";
          PartOf = [ config.wayland.systemd.target ];
        };
        Service = {
          ExecStart = lib.getExe (
            pkgs.writeShellApplication {
              name = "hyprland-watch";
              runtimeInputs = [
                pkgs.util-linux
                osConfig.systemd.package
              ];
              text = ''
                read -r pid <"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.lock"
                waitpid "$pid"
                systemctl --user unset-environment DISPLAY WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE
                systemctl --user --no-block stop graphical-session.target
              '';
            }
          );
          # started before Hyprland's environment is imported, it finds no instance
          Restart = "on-failure";
          RestartSec = 1;
        };
        Install.WantedBy = [ config.wayland.systemd.target ];
      };

      services.cliphist.enable = true;
      # the history persists in the cache dir; each Hyprland session starts with it empty
      systemd.user.services.cliphist.Service.ExecStartPre =
        "${lib.getExe config.services.cliphist.package} wipe";

      services.hyprpolkitagent.enable = true;

      services.hyprpaper = {
        enable = true;
        settings = {
          splash = false;
          wallpaper = [
            {
              monitor = "*";
              path = "${./assets/wallpaper.png}";
            }
          ];
        };
      };

      wayland.windowManager.hyprland = {
        enable = true;
        package = osConfig.programs.hyprland.package;
        # xdph ≥ 0.57 dropped the `hyprland` arg home-manager overrides; NixOS owns the portals
        portalPackage = null;
        # Hyprland ≥ 0.57 starts hyprland-session.target itself; keep only the env import
        systemd.extraCommands = [ ];
        settings = {
          mod._var = "SUPER";

          config = {
            general = {
              border_size = 2;
              gaps_in = 10;
              gaps_out = 15;
              col = {
                # libadwaita's border: the foreground at 15%
                inactive_border = "rgba(${hex adw.window_fg_color}26)";
                active_border = {
                  colors = [
                    "rgb(${hex adw.green_4})"
                    "rgb(${hex adw.green_4})"
                    "rgb(${hex adw.green_4})"
                    "rgb(${hex adw.accent_bg_color})"
                    "rgb(${hex adw.accent_bg_color})"
                    "rgb(${hex adw.accent_bg_color})"
                  ];
                  angle = 30;
                };
                nogroup_border = "rgb(${hex adw.warning_bg_color})";
                nogroup_border_active = "rgb(${hex adw.warning_color})";
              };
            };

            decoration = {
              rounding = 10;
              blur.enabled = false;
              # behind the launcher and shortcuts (layer rules in rules.nix), darker than the 0.4 default
              dim_around = 0.6;

              shadow = {
                range = 40;
                color = "rgba(0, 0, 0, 0.9)";
              };
            };

            animations.enabled = false;

            input = {
              kb_layout = osConfig.services.xserver.xkb.layout;
              kb_variant = osConfig.services.xserver.xkb.variant;
            };

            misc = {
              disable_hyprland_logo = true;
              disable_splash_rendering = true;
              focus_on_activate = true;
              background_color = "rgb(${hex adw.window_bg_color})";
              on_focus_under_fullscreen = 0;
              middle_click_paste = false;
              disable_autoreload = true;
              # a crashed hyprlock can be restarted instead of leaving the session dead
              allow_session_lock_restore = true;
            };

            ecosystem = {
              no_update_news = true;
              no_donation_nag = true;
            };

            dwindle.force_split = 2;
          };

          # outputs no hyprmoncfg profile has placed; its rules load last and win
          monitor = [
            {
              output = "";
              mode = "preferred";
              position = "auto";
              scale = 1;
            }
          ];

          on =
            let
              inherit (lib.generators) mkLuaInline;
              mkExecOn = event: cmd: {
                _args = [
                  event
                  (mkLuaInline "function() hl.exec_cmd(${builtins.toJSON cmd}) end")
                ];
              };
            in
            [
              # a reload redraws the wallpaper if it was lost
              (mkExecOn "config.reloaded" "systemctl --user try-restart hyprpaper.service")
            ];
        };
      };
    };
}
