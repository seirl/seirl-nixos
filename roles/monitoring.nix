{ config, lib, pkgs, fleet, ... }:

let
  cfg = config.my.roles.monitoring;
  grafanaFileProviderSecret = secretName: "$__file{${config.sops.secrets."${secretName}".path}}";
  tlsTargets = map (host: "${host}:443") fleet.probes.tls;
  httpTargets = fleet.probes.http;

  blackboxRelabelConfigs = [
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

  monitoredHosts = lib.attrNames (lib.filterAttrs (_: h: h.monitored or false) fleet.hosts);

  withSmartDeviceInfo = expr: "(${expr}) * on(instance, device) group_left(model_name, serial_number) smartctl_device";
  smartDeviceDesc = "{{ $labels.device }} ({{ $labels.model_name }}, S/N {{ $labels.serial_number }})";

  nodeExporterDashboard = pkgs.fetchurl {
    name = "node-exporter-full.json";
    url = "https://grafana.com/api/dashboards/1860/revisions/46/download";
    hash = "sha256-5Y3cXcU11MkB+U2pZIvD49Wue2946Y4YW86LKJlhzqM=";
  };

  smartctlDashboard = pkgs.fetchurl {
    name = "smartctl-exporter.json";
    url = "https://grafana.com/api/dashboards/22604/revisions/4/download";
    hash = "sha256-ah36BdFIcaprUz39hRzuYVzfp3diEBckmalMaOls5kY=";
  };

  grafanaDashboards = pkgs.runCommand "grafana-dashboards" { nativeBuildInputs = [ pkgs.jq ]; } ''
    mkdir -p $out
    cp ${nodeExporterDashboard} $out/node-exporter-full.json
    jq 'del(.__inputs) | .templating.list = [{
      name: "DS_PROMETHEUS",
      type: "datasource",
      query: "prometheus",
      hide: 2,
      refresh: 1
    }] + (.templating.list // [])' ${smartctlDashboard} > $out/smartctl-exporter.json
  '';

  homeDashboard = pkgs.writeText "home.json" (builtins.toJSON {
    title = "Home";
    uid = "home";
    schemaVersion = 39;
    editable = false;
    refresh = "30s";
    links = [
      { title = "Alert Rules"; type = "link"; url = "/alerting/list"; }
      { title = "Alertmanager"; type = "link"; url = "/alerting/groups?alertmanager=Alertmanager"; }
    ];
    panels = [
      {
        id = 1;
        title = "Hosts";
        type = "stat";
        gridPos = { x = 0; y = 0; w = 24; h = 4; };
        targets = [{
          expr = ''label_replace(up{job="node"}, "host", "$1", "instance", "([^:]+).*")'';
          instant = true;
          legendFormat = "{{host}}";
        }];
        options = {
          colorMode = "value";
          graphMode = "none";
          textMode = "value_and_name";
          wideLayout = false;
          justifyMode = "center";
          reduceOptions.calcs = [ "lastNotNull" ];
        };
        fieldConfig.defaults = {
          mappings = [{
            type = "value";
            options = {
              "0" = { text = "DOWN"; color = "red"; };
              "1" = { text = "UP"; color = "green"; };
            };
          }];
          links = [{
            title = "Open Node Exporter Full";
            url = "/d/rYdddlPWk/node-exporter-full?var-nodename=\${__field.labels.host}&var-node=\${__field.labels.instance}";
          }];
        };
      }
      {
        id = 2;
        title = "Active Prometheus Alerts";
        type = "table";
        gridPos = { x = 0; y = 4; w = 15; h = 12; };
        targets = [{ expr = ''ALERTS{alertstate=~"firing|pending"}''; instant = true; format = "table"; }];
        transformations = [{
          id = "organize";
          options = {
            excludeByName = {
              Time = true;
              __name__ = true;
              Value = true;
              job = true;
              attribute_flags_long = true;
              attribute_flags_short = true;
              attribute_id = true;
              attribute_value_type = true;
            };
            indexByName = {
              alertname = 0;
              severity = 1;
              alertstate = 2;
              instance = 3;
              device = 4;
              mountpoint = 5;
              name = 6;
              attribute_name = 7;
            };
            renameByName = {
              alertname = "Alert";
              severity = "Severity";
              alertstate = "State";
              instance = "Instance";
            };
          };
        }];
        fieldConfig.overrides = [
          {
            matcher = { id = "byName"; options = "Severity"; };
            properties = [
              { id = "custom.cellOptions"; value = { type = "color-background"; mode = "basic"; }; }
              { id = "custom.width"; value = 95; }
              {
                id = "mappings";
                value = [{
                  type = "value";
                  options = {
                    critical = { color = "red"; };
                    warning = { color = "orange"; };
                  };
                }];
              }
            ];
          }
          {
            matcher = { id = "byName"; options = "State"; };
            properties = [
              { id = "custom.cellOptions"; value = { type = "color-background"; mode = "basic"; }; }
              { id = "custom.width"; value = 85; }
              {
                id = "mappings";
                value = [{
                  type = "value";
                  options = {
                    firing = { color = "red"; };
                    pending = { color = "orange"; };
                  };
                }];
              }
            ];
          }
        ];
      }
      {
        id = 3;
        title = "Dashboards";
        type = "dashlist";
        gridPos = { x = 15; y = 4; w = 9; h = 12; };
        options = {
          showSearch = true;
          showStarred = false;
          showRecentlyViewed = false;
          showHeadings = false;
          maxItems = 20;
        };
      }
    ];
  });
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

      exporters.blackbox = {
        enable = true;
        listenAddress = "127.0.0.1";
        port = 9115;
        configFile = pkgs.writeText "blackbox.yml" (builtins.toJSON {
          modules = {
            tls_connect = {
              prober = "tcp";
              timeout = "5s";
              tcp.tls = true;
            };
            http_2xx = {
              prober = "http";
              timeout = "10s";
            };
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
                  alert = "SystemdUnitFailed";
                  expr = ''node_systemd_unit_state{state="failed"} == 1'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = "Systemd unit {{ $labels.name }} failed on {{ $labels.instance }}";
                }
                {
                  alert = "SystemdUserUnitFailed";
                  expr = ''systemd_unit_state{state="failed"} == 1'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = "Systemd user unit {{ $labels.name }} failed on {{ $labels.instance }}";
                }
                # Require both < 10% and < 50 GiB free so small mounts (/boot, /) still
                # alert proportionally while large data drives (/srv/data1) don't page
                # when hundreds of GiB remain free; exclude removable media mounts.
                {
                  alert = "DiskSpaceLow";
                  expr = ''(node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*",mountpoint!~"/run/media/.*"} / node_filesystem_size_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*",mountpoint!~"/run/media/.*"}) * 100 < 10 and node_filesystem_avail_bytes < 50 * 1024^3 and node_filesystem_readonly == 0'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = ''Low disk space on {{ $labels.instance }} ({{ $labels.mountpoint }}): {{ printf "%.1f" $value }}% free'';
                }
                {
                  alert = "FilesystemReadOnly";
                  expr = ''node_filesystem_readonly{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*",mountpoint!~"/nix/store|/run/media/.*"} == 1'';
                  for = "5m";
                  labels.severity = "critical";
                  annotations.summary = "Filesystem {{ $labels.mountpoint }} is read-only on {{ $labels.instance }}";
                }
                {
                  alert = "InodesLow";
                  expr = ''(node_filesystem_files_free{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*",mountpoint!~"/run/media/.*"} / node_filesystem_files{fstype!~"tmpfs|ramfs|overlay|squashfs|fuse\\..*",mountpoint!~"/run/media/.*"}) * 100 < 10 and node_filesystem_files > 0 and node_filesystem_readonly == 0'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = ''Low free inodes on {{ $labels.instance }} ({{ $labels.mountpoint }}): {{ printf "%.1f" $value }}% free'';
                }
                {
                  alert = "OomKillDetected";
                  expr = "increase(node_vmstat_oom_kill[15m]) > 0";
                  for = "0m";
                  labels.severity = "warning";
                  annotations.summary = "OOM kill detected on {{ $labels.instance }}";
                }
                {
                  alert = "ClockUnsynchronized";
                  expr = "node_timex_sync_status == 0 or abs(node_timex_offset_seconds) > 0.5";
                  for = "30m";
                  labels.severity = "warning";
                  annotations.summary = "Clock unsynchronized or skewed on {{ $labels.instance }}";
                }
                {
                  alert = "SoftwareRaidDegraded";
                  expr = ''node_md_disks_required > ignoring(state) node_md_disks{state="active"}'';
                  for = "5m";
                  labels.severity = "critical";
                  annotations.summary = "Software RAID array {{ $labels.device }} is degraded on {{ $labels.instance }}";
                }
                {
                  alert = "RebootRequired";
                  expr = "nixos_reboot_required == 1";
                  for = "24h";
                  labels.severity = "warning";
                  annotations.summary = "Reboot required on {{ $labels.instance }} (kernel/initrd updated)";
                }
                {
                  alert = "SystemUpdateOverdue";
                  expr = "(time() - nixos_nixpkgs_last_modified_seconds) / 86400 > 60";
                  for = "1h";
                  labels.severity = "warning";
                  annotations.summary = ''NixOS nixpkgs on {{ $labels.instance }} is {{ printf "%.0f" $value }} days old'';
                }
              ];
            }
            {
              name = "smart";
              rules = [
                {
                  alert = "SmartStatusFailed";
                  expr = withSmartDeviceInfo "smartctl_device_smart_status == 0";
                  for = "5m";
                  labels.severity = "critical";
                  annotations.summary = "SMART health check failed for ${smartDeviceDesc} on {{ $labels.instance }}";
                }
                {
                  alert = "SmartCriticalWarning";
                  expr = withSmartDeviceInfo "smartctl_device_critical_warning > 0";
                  for = "5m";
                  labels.severity = "critical";
                  annotations.summary = "NVMe critical warning for ${smartDeviceDesc} on {{ $labels.instance }}";
                }
                {
                  alert = "SmartMediaErrors";
                  expr = withSmartDeviceInfo "increase(smartctl_device_media_errors[1h]) > 0";
                  for = "0m";
                  labels.severity = "warning";
                  annotations.summary = "NVMe media errors increasing for ${smartDeviceDesc} on {{ $labels.instance }}";
                }
                {
                  alert = "SmartAvailableSpareLow";
                  expr = withSmartDeviceInfo "smartctl_device_available_spare < smartctl_device_available_spare_threshold";
                  for = "15m";
                  labels.severity = "critical";
                  annotations.summary = "NVMe available spare ({{ $value }}%) below threshold for ${smartDeviceDesc} on {{ $labels.instance }}";
                }
                {
                  alert = "SmartSataBadSectors";
                  expr = withSmartDeviceInfo ''smartctl_device_attribute{attribute_name=~"Reallocated_Sector_Ct|Current_Pending_Sector|Offline_Uncorrectable", attribute_value_type="raw"} > 0'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = "SMART {{ $labels.attribute_name }} = {{ $value }} for ${smartDeviceDesc} on {{ $labels.instance }}";
                }
                {
                  alert = "SmartHighTemperature";
                  expr = withSmartDeviceInfo ''smartctl_device_temperature{temperature_type="current"} > 70'';
                  for = "15m";
                  labels.severity = "warning";
                  annotations.summary = "High drive temperature ({{ $value }}°C) for ${smartDeviceDesc} on {{ $labels.instance }}";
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
            {
              name = "http";
              rules = [
                {
                  alert = "HttpProbeFailed";
                  expr = ''probe_success{job="blackbox-http"} == 0'';
                  for = "15m";
                  labels.severity = "critical";
                  annotations.summary = "HTTP probe failed for {{ $labels.instance }}";
                }
              ];
            }
          ];
        })
      ];

      scrapeConfigs = [
        {
          job_name = "node";
          static_configs = [{
            targets = map (h: "${h}:${toString config.services.prometheus.exporters.node.port}") monitoredHosts;
          }];
        }
        {
          job_name = "systemd-user";
          static_configs = [{
            targets = map (h: "${h}:9558") monitoredHosts;
          }];
        }
        {
          job_name = "smartctl";
          scrape_interval = "60s";
          static_configs = [{
            targets = map (h: "${h}:${toString config.services.prometheus.exporters.smartctl.port}") monitoredHosts;
          }];
        }
        {
          job_name = "blackbox-tls";
          metrics_path = "/probe";
          params.module = [ "tls_connect" ];
          static_configs = [{
            targets = tlsTargets;
          }];
          relabel_configs = blackboxRelabelConfigs;
        }
        {
          job_name = "blackbox-http";
          scrape_interval = "60s";
          metrics_path = "/probe";
          params.module = [ "http_2xx" ];
          static_configs = [{
            targets = httpTargets;
          }];
          relabel_configs = blackboxRelabelConfigs;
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
        dashboards.default_home_dashboard_path = "${homeDashboard}";
        plugins = {
          preinstall_disabled = true;
          disable_plugins = lib.concatStringsSep "," [
            "grafana-assistantonboarding-app"
            "grafana-advisor-app"
            "grafana-metricsdrilldown-app"
            "grafana-lokiexplore-app"
            "grafana-exploretraces-app"
            "grafana-pyroscope-app"
          ];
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
        dashboards.settings.providers = [
          {
            name = "default";
            options.path = grafanaDashboards;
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
