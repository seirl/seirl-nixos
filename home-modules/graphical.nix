{ config, lib, pkgs, ... }:

let
  cfg = config.my.home.graphical;
in
{
  options = {
    my.home.graphical = {
      enable = lib.mkEnableOption "Graphical machine";
      dpi = lib.mkOption {
        type = lib.types.nullOr lib.types.int;
        default = null;
        description = "X11 DPI to set via Xft.dpi";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    my.home.i3.enable = true;
    my.home.sway.enable = true;
    my.home.gnome.enable = true;
    my.home.alacritty.enable = true;
    my.home.wezterm.enable = true;
    my.home.urxvt.enable = true;
    my.home.xcompose.enable = true;
    my.home.vscode.enable = true;
    my.home.nvim.graphical = true;

    services.dunst.enable = true;

    services.autorandr.enable = lib.mkDefault true;

    home.sessionVariables = {
      TERMINAL = "wezterm";
    };

    xresources.properties = lib.mkIf (cfg.dpi != null) {
      "Xft.dpi" = cfg.dpi;
    };
  };
}
