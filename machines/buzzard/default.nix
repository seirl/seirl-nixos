{ name, config, pkgs, mkPkgs, ... }:

{
  imports = [
    ./hardware.nix
  ];

  system.stateVersion = "22.11";

  nixpkgs.pkgs = mkPkgs {
    localSystem = "x86_64-linux";
    crossSystem = "armv6l-linux";
    config.allowUnsupportedSystem = true;
  };

  time.timeZone = "Europe/Paris";
}
