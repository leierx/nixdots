{
  flake.modules.nixos.plymouth = {
    boot = {
      plymouth.enable = true;

      consoleLogLevel = 0;

      kernelParams = [
        "quiet"
        "systemd.show_status=false"
        "rd.systemd.show_status=false"
      ];
    };
  };
}
