{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.seedbox;
  transmissionRpcPort = 9091;
  transmissionSettings = config.services.transmission.settings;
  requiredMounts =
    [ transmissionSettings.download-dir ]
    ++ lib.optional transmissionSettings.incomplete-dir-enabled transmissionSettings.incomplete-dir;
in
{
  options = {
    my.roles.seedbox.enable = lib.mkEnableOption "Seedbox";
    my.roles.seedbox.vhost = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "torrent.example.com";
      description = "Hostname of the nginx vhost.";
    };
    my.roles.seedbox.downloadDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/srv/data1/transmission/Downloads";
      description = "Directory where completed downloads are stored.";
    };
    my.roles.seedbox.incompleteDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/srv/data1/transmission/.incomplete";
      description = "Directory where incomplete downloads are stored.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.transmission = {
      enable = true;
      package = pkgs.transmission_4;
      downloadDirPermissions = lib.mkIf (cfg.downloadDir != null || cfg.incompleteDir != null) "750";
      settings = {
        rpc-enabled = true;
        rpc-port = transmissionRpcPort;
        rpc-host-whitelist = "";
        rpc-host-whitelist-enabled = false;
      }
      // lib.optionalAttrs (cfg.downloadDir != null) {
        download-dir = cfg.downloadDir;
      }
      // lib.optionalAttrs (cfg.incompleteDir != null) {
        incomplete-dir = cfg.incompleteDir;
      };
    };

    systemd.services.transmission-setup.unitConfig.RequiresMountsFor = requiredMounts;

    # Transmission 3.0 leaks memory like crazy, restrict it to 2GB RAM and auto
    # restart.
    systemd.services.transmission = {
      requires = [ "transmission-setup.service" ];
      after = [ "transmission-setup.service" ];
      unitConfig.RequiresMountsFor = requiredMounts;
      serviceConfig = {
        Restart = "always";
        RestartSec = 5;
        MemoryMax = "2G";
      };
    };


    sops.secrets."seedbox/transmission-htpasswd" = {
      owner = config.users.users.nginx.name;
    };
    sops.secrets."seedbox/downloads-htpasswd" = {
      owner = config.users.users.nginx.name;
    };

    users.users.nginx.extraGroups = [ "transmission" "secrets" ];
    services.nginx.virtualHosts."${cfg.vhost}" = {
      forceSSL = true;
      enableACME = true;

      locations."/download" = {
        extraConfig = ''
          rewrite ^([^.]*[^/])$ $1/ permanent;  # Add trailing slash
        '';
      };

      locations."/download/" = {
        alias = "${config.services.transmission.settings.download-dir}/";
        basicAuthFile = config.sops.secrets."seedbox/downloads-htpasswd".path;
        extraConfig = ''
          autoindex on;
        '';
      };

      locations."/" = {
        basicAuthFile = config.sops.secrets."seedbox/transmission-htpasswd".path;
        proxyPass = "http://127.0.0.1:${toString transmissionRpcPort}";
      };
    };
  };
}
