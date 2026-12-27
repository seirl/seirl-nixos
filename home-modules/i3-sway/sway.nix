{ config, lib, pkgs, ... }:

let
  cfg = config.my.home.sway;
  wincwd = lib.getExe pkgs.swaycwd;
  common = import ./common.nix {
    inherit lib pkgs wincwd;
    isSway = true;
    terminal = config.home.sessionVariables.TERMINAL;
  };
  inherit (common) mod execPrefix;

  swayScreenshot = pkgs.writeShellScript "sway-screenshot" ''
    region=$(${lib.getExe pkgs.slurp}) || exit 0
    ${lib.getExe pkgs.grim} -g "$region" - | ${lib.getExe' pkgs.wl-clipboard "wl-copy"}
  '';
in
{
  options = {
    my.home.sway = {
      enable = lib.mkEnableOption "Enable sway config";
    };
  };

  config = lib.mkIf cfg.enable {
    my.home.i3status.enable = lib.mkDefault true;

    home.sessionVariables = {
      NIXOS_OZONE_WL = "1";
    };

    wayland.windowManager.sway = {
      enable = true;
      wrapperFeatures.gtk = true;

      config = common.config // {
        menu = lib.getExe' pkgs.wmenu "wmenu-run";

        keybindings = lib.mkOptionDefault (common.keybindings // {
          # Lock & suspend
          "${mod}+o" = "${execPrefix}${lib.getExe pkgs.swaylock} -c 000000";
          "${mod}+Shift+o" = "${execPrefix}${lib.getExe pkgs.swaylock} -f -c 000000 && sudo systemctl suspend";

          # Screenshots
          "${mod}+Print" = "${execPrefix}${swayScreenshot}";
        });

        input = {
          "type:keyboard" = {
            xkb_layout = "us";
            xkb_variant = "altgr-intl";
            xkb_options = "compose:menu,caps:swapescape";
            xkb_numlock = "enabled";
          };
        };
      };

      inherit (common) extraConfig;
    };
  };
}
