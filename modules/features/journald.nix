{
  flake.modules.nixos.journald = {
    services.journald.settings.Journal.MaxRetentionSec = "90day";
  };
}
