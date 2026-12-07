{
  flake.modules.homeManager.hyprland = {
    wayland.windowManager.hyprland = {
      settings = {
        window_rule = [
          {
            match.initial_class = "^(nm-openconnect-auth-dialog|nm-connection-editor)$";
            float = true;
            pin = true;
            center = true;
            size = [
              640
              510
            ];
          }
          {
            match = {
              initial_class = "^md\\.obsidian\\.Obsidian$";
              initial_title = "^Settings - .*$";
            };
            float = true;
            center = true;
            size = [
              900
              700
            ];
          }
          {
            match.class = ".*";
            suppress_event = "maximize";
          }
          {
            match.float = false;
            no_shadow = true;
          }
          # smart gaps / no gaps when single client (wiki recipe; v counts a group once)
          {
            match = {
              workspace = "w[tv1]";
              float = false;
            };
            border_size = 0;
            rounding = 0;
          }
          {
            match = {
              workspace = "f[1]";
              float = false;
            };
            border_size = 0;
            rounding = 0;
          }
        ];

        workspace_rule = [
          {
            workspace = "w[tv1]";
            gaps_out = 0;
            gaps_in = 0;
          }
          {
            workspace = "f[1]";
            gaps_out = 0;
            gaps_in = 0;
          }
        ];
      };

    };
  };
}
