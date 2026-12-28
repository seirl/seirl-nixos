{ name, config, lib, fleet, ... }:

let
  cfg = config.my.roles.monitoring-agent;
in
{
  options.my.roles.monitoring-agent = {
    enable = lib.mkEnableOption "Monitoring agent (Prometheus exporters over WireGuard)";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.roles.vpn-peer.enable;
        message = "my.roles.monitoring-agent requires my.roles.vpn-peer to be enabled.";
      }
      {
        assertion = fleet.hosts.${name}.monitored or false;
        message = "my.roles.monitoring-agent requires fleet.hosts.${name}.monitored = true in fleet.nix.";
      }
    ];

    services.prometheus.exporters.node = {
      enable = true;
      listenAddress = "";
      enabledCollectors = [ "systemd" ];
    };

    services.prometheus.exporters.smartctl = {
      enable = true;
      listenAddress = "";
    };

    networking.firewall.interfaces.wgseirl.allowedTCPPorts = [
      config.services.prometheus.exporters.node.port
      config.services.prometheus.exporters.smartctl.port
    ];
  };
}
