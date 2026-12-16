{ inputs, ... }:
{
  flake.modules.nixos.nixpkgs = {
    nixpkgs.config.allowUnfree = true;
    # Discord 1.0.171 dropped the legacy module updater; fixed in nixpkgs#602224 (not yet on nixos-26.11)
    nixpkgs.overlays = [
      (_: prev: {
        discord = prev.discord.override {
          unwrappedDiscord = prev.discord.unwrappedDiscord.overrideAttrs (old: {
            nativeBuildInputs = old.nativeBuildInputs ++ [ prev.jq ];
            postInstall = (old.postInstall or "") + ''
              for app in $out/opt/*/; do
                jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                  "$app/resources/build_info.json" > build_info.json
                install -m444 build_info.json "$app/resources/build_info.json"
              done
            '';
          });
        };
      })
    ];
  };

  flake.modules.nixos.unstable-nixpkgs =
    { config, pkgs, ... }:
    {
      nixpkgs.overlays = [
        (final: prev: {
          unstable = import inputs.nixpkgs-unstable {
            inherit (pkgs.stdenv.hostPlatform) system;
            inherit (config.nixpkgs) config;
          };
        })
      ];
    };
}
