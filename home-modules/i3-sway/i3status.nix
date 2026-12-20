{ config, lib, ... }:

let
  cfg = config.my.home.i3status;
in
{
  options = {
    my.home.i3status = {
      enable = lib.mkEnableOption "Enable i3status";
      showBattery = lib.mkEnableOption "Show battery status in i3status";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.i3status = {
      enable = true;
      general.interval = 1;
      modules = {
        ipv6.enable = false;
        "disk /".enable = false;
        "memory".enable = false;

        "battery all".enable = cfg.showBattery;

        "wireless _first_" = {
          enable = true;
          settings = {
            format_up = "W: (%quality at %essid) %ip";
            format_down = "W: ø";
          };
        };

        "ethernet _first_" = {
          enable = true;
          settings = {
            format_up = "E: %ip (%speed)";
            format_down = "E: ø";
          };
        };

        "volume master" = {
          enable = true;
          position = 7;
        };
      };
    };
  };
}
