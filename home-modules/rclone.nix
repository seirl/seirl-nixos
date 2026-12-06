{ config, lib, pkgs, ... }:

let
  cfg = config.my.home.rclone;
in
{
  options = {
    my.home.rclone = {
      enable = lib.mkEnableOption "Enable rclone config";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets."gdrive/client_id" = {
      path = "${config.xdg.configHome}/rclone/secrets/gdrive/client_id";
    };
    sops.secrets."gdrive/client_secret" = {
      path = "${config.xdg.configHome}/rclone/secrets/gdrive/client_secret";
    };
    sops.secrets."gdrive/token" = {
      path = "${config.xdg.configHome}/rclone/secrets/gdrive/token";
    };

    programs.rclone = {
      enable = true;
      remotes.gdrive = {
        config = {
          type = "drive";
          scope = "drive";
        };
        secrets = {
          client_id = config.sops.secrets."gdrive/client_id".path;
          client_secret = config.sops.secrets."gdrive/client_secret".path;
          token = config.sops.secrets."gdrive/token".path;
        };
      };
    };
  };
}
