{ lib, ... }:

{
  imports = [
    ./satisfactory.nix
    ./wow.nix
  ];

  options = {
    my.home.gaming.enable = lib.mkEnableOption "Gaming profile";
  };
}
