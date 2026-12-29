{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.gaming;
in
{
  imports = [
    ./satisfactory.nix
    ./steam.nix
    ./streaming.nix
    ./wow.nix
  ];

  options.my.roles.gaming = {
    enable = lib.mkEnableOption "Gaming computer";

    user = lib.mkOption {
      type = lib.types.str;
      default = "seirl";
      description = "Primary gaming user (for Moonshine and game backups).";
    };
  };

  config = lib.mkIf cfg.enable {
    my.roles.gaming.steam.enable = lib.mkDefault true;
    my.roles.gaming.streaming.enable = lib.mkDefault true;
    my.roles.gaming.wow.enable = lib.mkDefault true;
    my.roles.gaming.satisfactory.enable = lib.mkDefault true;

    environment.systemPackages = with pkgs; [
      pkgs.wineWow64Packages.staging
      winetricks
    ];

    hardware.graphics.enable32Bit = true;
  };
}
