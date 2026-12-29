{ name, config, lib, pkgs, fleet, nixpkgs, ... }:

let
  cfg = config.my.roles.monitoring-agent;
  systemdUserExporterPort = 9558;
  textfileDir = "/run/prometheus-node-exporter-textfile";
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
        message = "my.roles.monitoring-agent requires fleet.hosts.${name}.monitored = true in infra/fleet.nix.";
      }
    ];

    services.prometheus.exporters.node = {
      enable = true;
      listenAddress = "";
      enabledCollectors = [ "systemd" ];
      extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];
    };

    systemd.services.prometheus-nixos-metrics = {
      description = "Export NixOS reboot and update status metrics for Prometheus";
      before = [ "prometheus-node-exporter.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        User = config.services.prometheus.exporters.node.user;
        Group = config.services.prometheus.exporters.node.group;
        RuntimeDirectory = baseNameOf textfileDir;
        RuntimeDirectoryPreserve = "yes";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateNetwork = true;
        NoNewPrivileges = true;
      };
      script = ''
        booted="$(readlink /run/booted-system/{kernel,initrd,kernel-modules})"
        current="$(readlink /run/current-system/{kernel,initrd,kernel-modules})"
        [ "$booted" = "$current" ] && reboot_required=0 || reboot_required=1

        cat > "${textfileDir}/.nixos.prom.tmp" <<EOF
        # HELP nixos_reboot_required Whether the running kernel/initrd differs from the current NixOS system.
        # TYPE nixos_reboot_required gauge
        nixos_reboot_required $reboot_required
        # HELP nixos_nixpkgs_last_modified_seconds Unix timestamp of the nixpkgs input in flake.lock.
        # TYPE nixos_nixpkgs_last_modified_seconds gauge
        nixos_nixpkgs_last_modified_seconds ${toString nixpkgs.lastModified}
        EOF
        mv "${textfileDir}/.nixos.prom.tmp" "${textfileDir}/nixos.prom"
      '';
    };

    systemd.timers.prometheus-nixos-metrics = {
      description = "Periodically refresh NixOS Prometheus textfile metrics";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnUnitActiveSec = "15m";
      };
    };

    services.prometheus.exporters.smartctl = {
      enable = true;
      listenAddress = "";
    };

    systemd.user.services.prometheus-systemd-user-exporter = {
      description = "Prometheus systemd user exporter";
      wantedBy = [ "default.target" ];
      unitConfig.ConditionUser = "seirl";
      serviceConfig = {
        ExecStart = "${pkgs.prometheus-systemd-exporter}/bin/systemd_exporter --systemd.collector.user --web.listen-address=:${toString systemdUserExporterPort}";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    networking.firewall.interfaces.wgseirl.allowedTCPPorts = [
      config.services.prometheus.exporters.node.port
      config.services.prometheus.exporters.smartctl.port
      systemdUserExporterPort
    ];
  };
}
