{ config, lib, pkgs, ... }:

let
  cfg = config.my.home.i3;
  wincwd = lib.getExe pkgs.xcwd;
  common = import ./common.nix {
    inherit lib pkgs wincwd;
    isSway = false;
    terminal = config.home.sessionVariables.TERMINAL;
  };
  inherit (common) mod execPrefix;
in
{
  options = {
    my.home.i3 = {
      enable = lib.mkEnableOption "Enable i3 config";
    };
  };

  config = lib.mkIf cfg.enable {
    my.home.i3status.enable = lib.mkDefault true;

    xsession.windowManager.i3 = {
      enable = true;
      config = common.config // {
        keybindings = lib.mkOptionDefault (common.keybindings // {
          # Lock & suspend
          "${mod}+o" = "${execPrefix}${lib.getExe pkgs.i3lock} -c 000000";
          "${mod}+Shift+o" = "${execPrefix}sudo systemctl suspend & ${lib.getExe pkgs.i3lock} -c 000000";

          # Screenshots
          "${mod}+Print" = "${execPrefix}${lib.getExe pkgs.escrotum} -C -s";
        });
      };
      inherit (common) extraConfig;
    };
  };
}
