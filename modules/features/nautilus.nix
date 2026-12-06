{
  flake.modules.nixos.nautilus =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        nautilus
        # GNOME's own thumbnailers; Papers brings the PDF one
        glycin-thumbnailer
        gst-thumbnailers
        gnome-epub-thumbnailer
      ];
      services.gnome = {
        sushi.enable = true;
        localsearch.enable = true;
      };
      # the indexer runs only where XDG_SESSION_CLASS reached the user manager, as gnome-session does
      systemd.user.services.localsearch-3.unitConfig.ConditionEnvironment = "";
      services.gvfs.enable = true;

      xdg.mime.defaultApplications."inode/directory" = "org.gnome.Nautilus.desktop";

      # file dialogs are Nautilus too; everything else stays Hyprland's portal and GTK's
      xdg.portal = {
        extraPortals = [ pkgs.xdg-desktop-portal-gnome ];
        config.hyprland = {
          default = [
            "hyprland"
            "gtk"
          ];
          "org.freedesktop.impl.portal.FileChooser" = [ "gnome" ];
        };
      };
    };

  flake.modules.homeManager.nautilus =
    { pkgs, lib, ... }:
    {
      xdg.dataFile."nautilus/scripts/Copy Path".source = lib.getExe (
        pkgs.writeShellApplication {
          name = "nautilus-copy-path";
          runtimeInputs = [ pkgs.wl-clipboard ];
          text = ''
            paths=''${NAUTILUS_SCRIPT_SELECTED_FILE_PATHS%$'\n'}
            [[ -n $paths ]] || exit 1
            printf '%s' "$paths" | wl-copy
          '';
        }
      );

      dconf.settings."org/gnome/nautilus/preferences" = {
        show-create-link = true;
        show-delete-permanently = true;
      };

      # the keys stay with Nautilus, whose selection Sushi follows and whose Space closes it; it asks for focus on each file
      wayland.windowManager.hyprland.settings.window_rule = [
        {
          match.class = "^org\\.gnome\\.NautilusPreviewer$";
          no_initial_focus = true;
          focus_on_activate = false;
        }
      ];
    };
}
