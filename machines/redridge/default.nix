{ name, config, pkgs, ... }:

{
  imports = [
    ./hardware.nix
    ./network.nix
  ];

  system.stateVersion = "22.11";

  my.roles.vpn-peer.enable = true;
  my.roles.monitoring-agent.enable = true;

  my.roles.gaming.enable = true;
  my.roles.backup.enable = true;
  my.roles.graphical.enable = true;
  my.roles.nvidia.enable = true;
  hardware.nvidia.open = false;
  hardware.nvidia.branch = "legacy_580";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.efi.efiSysMountPoint = "/boot/efi";

  time.timeZone = "Europe/Paris";

  my.roles.antigravity-hub = {
    enable = true;
    user = "seirl";
    workingDirectory = "/home/seirl";
  };
}
