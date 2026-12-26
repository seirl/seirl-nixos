{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.monitoring;
  grafanaFileProviderSecret = secretName: "$__file{${config.sops.secrets."${secretName}".path}}";
  tlsTargets = map (host: "${host}:443") (
    lib.unique (
      lib.concatMap (c: [ c.domain ] ++ c.extraDomainNames)
        (lib.attrValues config.security.acme.certs)
    )
  );
in
{
  options = {
    my.roles.monitoring = {
      enable = lib.mkEnableOption "Enable monitoring";
      vhost = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        example = "monitoring.example.com";
        description = "Hostname of the nginx vhost.";
      };
      alertEmail = lib.mkOption {
        type = lib.types.str;
        default = "antoine.pietri1+alerts@gmail.com";
        description = "Recipient email address for Prometheus alerts.";
      };
      alertFrom = lib.mkOption {
        type = lib.types.str;
        default = "alerts@koin.fr";
        description = "Sender email address for Prometheus alerts.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services.postfix.enable = true;

    sops.secrets."grafana/secret_key" = {
      owner = "grafana";
      group = "grafana";
    };
    sops.secrets."grafana/admin_password" = {
      owner = "grafana";
      group = "grafana";
    };

    services.prometheus = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9001;

      exporters.node = {
        enable = true;
        listenAddress = "127.0.0.1";
        port = 9002;
        enabledCollectors = [ "systemd" ];
      };

      exporters.blackbox = {
        enable = true;
        listenAddress = "127.0.0.1";
        port = 9115;
        configFile = pkgs.writeText "blackbox.yml" (builtins.toJSON {
          modules.tls_connect = {
            prober = "tcp";
            timeout = "5s";
            tcp.tls = true;
          };
        });
      };

      alertmanager = {
        enable = true;
        listenAddress = "127.0.0.1";
        port = 9093;
        webExternalUrl = "https://${cfg.vhost}/alerting/groups";
        extraFlags = [ "--web.route-prefix=/" ];
        configuration = {
          global = {
            smtp_smarthost = "127.0.0.1:25";
            smtp_from = cfg.alertFrom;
            smtp_require_tls = false;
          };
          route = {
            receiver = "email";
            group_by = [ "alertname" "instance" ];
            group_wait = "30s";
            group_interval = "5m";
            repeat_interval = "24h";
          };
          receivers = [
            {
              name = "email";
              email_configs = [
                {
                  to = cfg.alertEmail;
                  send_resolved = true;
                }
              ];
            }
          ];
        };
      };

      alertmanagers = [
        {
          static_configs = [{
            targets = [ "127.0.0.1:${toString config.services.prometheus.alertmanager.port}" ];
          }];
        }
      ];

      rules = [
        (builtins.toJSON {
          groups = [
            {
              name = "system";
              rules = [
                {
                  alert = "TargetDown";
                  expr = ''up{always_on="true"} == 0'';
                  for = "15m";
                  labels.severity = "critical";
                  annotations.summary = "Prometheus target {{ $labels.job }} ({{ $labels.instance }}) is down";
                }
                {
                  alert = "SystemdUnitFailed";
                  expr = ''node_systemd_unit_state{state="failed"} == 1'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = "Systemd unit {{ $labels.name }} failed on {{ $labels.instance }}";
                }
                {
                  alert = "DiskSpaceLow";
                  expr = ''(node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*"} / node_filesystem_size_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*"}) * 100 < 10 and node_filesystem_readonly == 0'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = ''Low disk space on {{ $labels.instance }} ({{ $labels.mountpoint }}): {{ printf "%.1f" $value }}% free'';
                }
              ];
            }
            {
              name = "tls";
              rules = [
                {
                  alert = "TlsCertExpiringSoon";
                  expr = "(probe_ssl_earliest_cert_expiry - time()) / 86400 < 14 and probe_ssl_earliest_cert_expiry > 0";
                  for = "1h";
                  labels.severity = "warning";
                  annotations.summary = ''TLS certificate for {{ $labels.instance }} expires in {{ printf "%.1f" $value }} days'';
                }
                {
                  alert = "TlsProbeFailed";
                  expr = ''probe_success{job="blackbox-tls"} == 0'';
                  for = "15m";
                  labels.severity = "critical";
                  annotations.summary = "TLS probe failed for {{ $labels.instance }}";
                }
              ];
            }
          ];
        })
      ];

      scrapeConfigs = [
        {
          job_name = config.networking.hostName;
          static_configs = [{
            targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.node.port}" ];
            labels.always_on = "true";
          }];
        }
        {
          job_name = "blackbox-tls";
          metrics_path = "/probe";
          params.module = [ "tls_connect" ];
          static_configs = [{
            targets = tlsTargets;
            labels.always_on = "true";
          }];
          relabel_configs = [
            {
              source_labels = [ "__address__" ];
              target_label = "__param_target";
            }
            {
              source_labels = [ "__param_target" ];
              target_label = "instance";
            }
            {
              target_label = "__address__";
              replacement = "127.0.0.1:${toString config.services.prometheus.exporters.blackbox.port}";
            }
          ];
        }
      ];
    };

    services.grafana = {
      enable = true;
      settings = {
        server = {
          domain = cfg.vhost;
          root_url = "https://${cfg.vhost}/";
          http_port = 3541;
        };
        security = {
          admin_password = grafanaFileProviderSecret "grafana/admin_password";
          secret_key = grafanaFileProviderSecret "grafana/secret_key";
        };
        database.wal = true;
      };
      provision = {
        enable = true;
        datasources.settings.datasources = [
          {
            name = "Prometheus";
            type = "prometheus";
            url = "http://127.0.0.1:${toString config.services.prometheus.port}";
            isDefault = true;
          }
          {
            name = "Alertmanager";
            type = "alertmanager";
            url = "http://127.0.0.1:${toString config.services.prometheus.alertmanager.port}";
            jsonData.implementation = "prometheus";
          }
        ];
      };
    };

    services.nginx.virtualHosts."${cfg.vhost}" = {
      forceSSL = true;
      enableACME = true;

      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString config.services.grafana.settings.server.http_port}";
      };
    };
  };
}
