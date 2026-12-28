{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.moonlight-web-stream;
  settingsFormat = pkgs.formats.json { };
  configFile = settingsFormat.generate "moonlight-web-stream-config.json" cfg.settings;
in
{
  options.my.roles.moonlight-web-stream = {
    enable = lib.mkEnableOption "Moonlight Web Stream server";

    package = lib.mkPackageOption pkgs "moonlight-web-stream-bin" { };

    port = lib.mkOption {
      type = lib.types.port;
      default = 38472;
      description = "TCP port for the moonlight-web-stream HTTP/WebSocket server.";
    };

    webrtcPortRange = {
      from = lib.mkOption {
        type = lib.types.port;
        default = 40000;
        description = "Start of UDP port range for WebRTC media.";
      };
      to = lib.mkOption {
        type = lib.types.port;
        default = 40100;
        description = "End of UDP port range for WebRTC media.";
      };
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open both the HTTP/WebSocket port and WebRTC UDP port range in the firewall.";
    };

    openWebrtcFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open the WebRTC UDP port range in the firewall.";
    };

    firewallInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "wg0" ];
      description = "Network interfaces on which to open the HTTP/WebSocket port.";
    };

    settings = lib.mkOption {
      type = lib.types.submodule {
        freeformType = settingsFormat.type;
      };
      default = { };
      description = "Configuration written to config.json for moonlight-web-stream.";
    };
  };

  config = lib.mkIf cfg.enable {
    my.roles.moonlight-web-stream.settings = {
      data_storage = {
        type = lib.mkDefault "json";
        path = lib.mkDefault "/var/lib/moonlight-web-stream/data.json";
        session_expiration_check_interval = lib.mkDefault {
          secs = 300;
          nanos = 0;
        };
      };
      webrtc = {
        ice_servers = lib.mkDefault [
          {
            urls = [
              "stun:stun.l.google.com:19302"
              "stun:stun1.l.google.com:3478"
            ];
            username = "";
            credential = "";
          }
        ];
        ice_server_script = lib.mkDefault null;
        port_range = lib.mkDefault null;
        nat_1to1 = lib.mkDefault null;
        include_loopback_candidates = lib.mkDefault true;
      };
      web_server = {
        bind_address = lib.mkDefault "0.0.0.0:${toString cfg.port}";
        certificate = lib.mkDefault null;
        url_path_prefix = lib.mkDefault "";
        session_cookie_secure = lib.mkDefault true;
        session_cookie_expiration = lib.mkDefault {
          secs = 86400;
          nanos = 0;
        };
        first_login_create_admin = lib.mkDefault true;
        first_login_assign_global_hosts = lib.mkDefault true;
        forwarded_header = lib.mkDefault null;
      };
      moonlight = {
        default_http_port = lib.mkDefault 47989;
        pair_device_name = lib.mkDefault "moonlight-web";
      };
      log = {
        # Silence ~7 Hz idle IDR INFO logs from moonlight-common-rust with damage-driven hosts
        level_filter = lib.mkDefault "WARN";
        file_path = lib.mkDefault null;
        dev_venator = lib.mkDefault false;
      };
    };

    systemd.services.moonlight-web-stream = {
      description = "Moonlight Web Stream server";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        ExecStart = "${lib.getExe cfg.package} -c ${configFile} --webrtc-port-range ${toString cfg.webrtcPortRange.from}:${toString cfg.webrtcPortRange.to}";
        DynamicUser = true;
        StateDirectory = "moonlight-web-stream";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    networking.firewall = {
      allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
      allowedUDPPortRanges = lib.mkIf (cfg.openFirewall || cfg.openWebrtcFirewall) [
        {
          from = cfg.webrtcPortRange.from;
          to = cfg.webrtcPortRange.to;
        }
      ];
      interfaces = lib.genAttrs cfg.firewallInterfaces (_: {
        allowedTCPPorts = [ cfg.port ];
      });
    };
  };
}
