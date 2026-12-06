{
  flake.modules.nixos.podman =
    { pkgs, ... }:
    {
      virtualisation.podman = {
        enable = true;
        dockerCompat = true;
        autoPrune.enable = true;
        defaultNetwork.settings.dns_enabled = true;
      };

      # short image names outside the shortnames list (compose files, docker run) try Docker Hub, then Quay
      virtualisation.containers.registries.settings.unqualified-search-registries = [
        "docker.io"
        "quay.io"
      ];

      environment.systemPackages = with pkgs; [ podman-compose ];
    };
}
