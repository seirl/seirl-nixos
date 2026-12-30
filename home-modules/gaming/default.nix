{ config, pkgs, lib, ... }:

let
  cfg = config.my.home.gaming;
in
{
  imports = [
    ./instawow.nix
    ./wow.nix
  ];

  options = {
    my.home.gaming.enable = lib.mkEnableOption "Gaming profile";
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      (pkgs.writeShellScriptBin "satisfactory" ''
        ${lib.getExe pkgs.steam} steam://rungameid/526870
      '')
    ];
  };
}
