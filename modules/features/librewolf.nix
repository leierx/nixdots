{
  flake.modules.homeManager.librewolf =
    { lib, ... }:
    let
      theme = "{487b9893-d527-4ff9-95b3-395b4fd02731}";
    in
    {
      # Home Manager links it on Linux whenever LibreWolf is on, though no Firefox host is set
      home.file.".mozilla/native-messaging-hosts".enable = false;

      programs.librewolf = {
        enable = true;

        policies = {
          ExtensionSettings =
            lib.mapAttrs
              (
                _: extension:
                {
                  installation_mode = "force_installed";
                  install_url = "https://addons.mozilla.org/firefox/downloads/latest/${extension.slug}/latest.xpi";
                }
                // removeAttrs extension [ "slug" ]
              )
              {
                "uBlock0@raymondhill.net" = {
                  slug = "ublock-origin";
                  default_area = "navbar";
                };
                "{446900e4-71c2-419f-a6a7-df9c091e268b}" = {
                  slug = "bitwarden-password-manager";
                  default_area = "navbar";
                };
                "sponsorBlocker@ajay.app" = {
                  slug = "sponsorblock";
                  default_area = "navbar";
                };
                "4chanx@gay.homo".slug = "4chanx";
                "{9959496f-a6b0-4bf4-a77d-0c1697b50f96}".slug = "pokemon-showdown-type-helper";
                ${theme}.slug = "dark-theme-extra-dark";
              };

          "3rdparty".Extensions."uBlock0@raymondhill.net".toOverwrite.filters = [
            "||dragonballdle.app/kalory.jpg$image"
            "||ad1n.net^$popup"
            "||dslvnp.com^$popup"
            "||goddess-game.com^$popup"
            "||dstmsz.click^$popup"
          ];

          EncryptedMediaExtensions.Enabled = true;
        };

        profiles.default = {
          settings = {
            "browser.startup.page" = 3;
            "browser.ctrlTab.sortByRecentlyUsed" = true;
            "browser.newtabpage.enabled" = false;
            "browser.toolbars.bookmarks.visibility" = "never";
            "general.autoScroll" = true;
            "intl.accept_languages" = "nb,en-us,en";
            "extensions.activeThemeID" = theme;

            # LibreWolf clears cookies and site data on every close
            "privacy.sanitize.sanitizeOnShutdown" = false;

            # RFP's 100 ms timer clamp triggers an infinite loop in claude.ai's streaming poll
            "privacy.resistFingerprinting.exemptedDomains" = "claude.ai,*.claude.ai";

            "media.gmp-manager.updateEnabled" = true;
            "media.gmp-widevinecdm.enabled" = true;
            "permissions.default.media-key-system-access" = 1;
          };

          search = {
            force = true;
            default = "startpage";
            privateDefault = "startpage";
          };
        };
      };

      # LibreWolf opens extension popups as "LibreWolf" and renames them after mapping, past static rules
      wayland.windowManager.hyprland.settings = {
        window_rule = [
          {
            match = {
              class = "^librewolf$";
              title = "^Extension: \\(Bitwarden Password Manager\\)";
            };
            float = true;
            center = true;
            size = [
              420
              640
            ];
          }
        ];

        on = [
          {
            _args = [
              "window.title"
              (lib.generators.mkLuaInline ''
                function(w)
                  if not w.mapped or w.floating then return end
                  if w.class == "librewolf" and w.title:find("^Extension: %(Bitwarden Password Manager%)") then
                    hl.dispatch(hl.dsp.window.float({ action = "enable", window = w }))
                    hl.dispatch(hl.dsp.window.resize({ x = 420, y = 640, window = w }))
                    hl.dispatch(hl.dsp.window.center({ window = w }))
                  end
                end'')
            ];
          }
        ];
      };
    };
}
