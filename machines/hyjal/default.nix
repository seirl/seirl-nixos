{ name, config, pkgs, fleet, ... }:

{
  imports = [
    ./hardware.nix
    ./network.nix
  ];

  system.stateVersion = "22.11";

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/vda";

  time.timeZone = "UTC";

  services.qemuGuest.enable = true;

  my.roles.vpn-peer.enable = true;

  my.roles.nginx.enable = true;
  my.roles.badeconomics.enable = true;
  my.roles.crowdbar = {
    enable = true;
    vhost = "crowdbar.koin.fr";
  };
  my.roles.epiquote = {
    enable = true;
    vhost = "epiquote.fr";
  };
  my.roles.monitoring = {
    enable = true;
    vhost = "grafana.koin.fr";
  };
  my.roles.monitoring-agent.enable = true;
  my.roles.seedbox = {
    enable = true;
    vhost = "torrent.koin.fr";
    downloadDir = "/srv/data1/transmission/Downloads";
    incompleteDir = "/srv/data1/transmission/.incomplete";
  };
  my.roles.irc-client = {
    enable = true;
    vhost = "weechat.koin.fr";
    users = [ config.users.users.seirl ];
  };
  my.roles.webuser = {
    enable = true;
    vhost = "koin.fr";
    user = config.users.users.seirl;
  };
  my.roles.backup = {
    enable = true;
    restic.dawarich = {
      postgresqlDatabases = [ config.services.dawarich.database.name ];
    };
  };

  # Pin version, upgrades are manual.
  services.postgresql.package = pkgs.postgresql_18;

  services.postfix.settings.main = {
    myhostname = fleet.hosts.hyjal.publicHost;
    inet_interfaces = "loopback-only";
  };

  services.dawarich = {
    enable = true;
    configureNginx = true;
    webPort = 3029;
    localDomain = "timeline.koin.fr";
  };
  services.nginx.virtualHosts."${config.services.dawarich.localDomain}" = {
    forceSSL = true;
    enableACME = true;
  };

  sops.secrets."moonlight-web/htpasswd" = {
    owner = config.users.users.nginx.name;
  };
  services.nginx.virtualHosts."play-dalaran.koin.fr" = {
    forceSSL = true;
    enableACME = true;

    locations."/" = {
      basicAuthFile = config.sops.secrets."moonlight-web/htpasswd".path;
      proxyPass = "http://${fleet.network.wireguard.subnet4}.${toString fleet.hosts.dalaran.wireguard.id}:38472";
      proxyWebsockets = true;
      extraConfig = ''
        proxy_set_header Authorization "";
        proxy_set_header X-Forwarded-User $remote_user;
        proxy_buffering off;
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
      '';
    };
  };
}
