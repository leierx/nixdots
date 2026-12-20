{ config, ... }:
{
  perSystem =
    { lib, pkgs, ... }:
    {
      formatter = pkgs.nixfmt-tree;

      checks = {
        format =
          pkgs.runCommand "nixfmt-check"
            {
              src = ../..;
              nativeBuildInputs = [ pkgs.nixfmt ];
            }
            ''
              find "$src" -name '*.nix' -type f -print0 | xargs -0 nixfmt --check
              touch "$out"
            '';
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        # the discarded context keeps the hosts from being built
        eval =
          pkgs.runCommand "eval-check"
            {
              drvs = builtins.map (
                system:
                builtins.unsafeDiscardStringContext
                  (system.config.system.build.isoImage or system.config.system.build.toplevel).drvPath
              ) (builtins.attrValues config.flake.nixosConfigurations);
            }
            ''
              echo "$drvs" > "$out"
            '';
      };
    };
}
