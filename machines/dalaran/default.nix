{ name, config, pkgs, fleet, ... }:

{
  imports = [
    ./hardware.nix
    ./network.nix
    ./printer.nix
  ];

  system.stateVersion = "25.05";

  my.roles.vpn-peer.enable = true;

  my.roles.antigravity-hub = {
    enable = true;
    user = "seirl";
    workingDirectory = "/home/seirl";
  };

  my.roles.gaming.enable = true;
  my.roles.backup.enable = true;
  my.roles.moonlight-web-stream = {
    enable = true;
    openWebrtcFirewall = true;
    settings.web_server.forwarded_header = {
      username_header = "X-Forwarded-User";
      auto_create_missing_user = true;
    };
  };
  networking.nftables.enable = true;
  networking.firewall.extraInputRules = ''
    iifname "wgseirl" ip saddr ${fleet.network.wireguard.subnet4}.${toString fleet.hosts.hyjal.wireguard.id} tcp dport ${toString config.my.roles.moonlight-web-stream.port} accept
  '';
  my.roles.graphical.enable = true;
  services.xserver.dpi = 109;
  my.roles.nvidia.enable = true;
  my.roles.nvidia.enableCuda = true;
  my.roles.samba_server.enable = true;
  my.roles.monitoring-agent.enable = true;

  environment.systemPackages = with pkgs; [
    anki-bin
    gocryptfs
    # config.nur.repos.k3a.ib-tws
    # (openai-whisper.override { cudaSupport = true; })
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  services.fwupd.enable = true;

  time.timeZone = "Europe/Zurich";

  services.logind.settings.Login = {
    HandlePowerKey = "suspend";
    HandlePowerKeyLongPress = "poweroff";
  };

  # Bluetooth
  hardware.bluetooth.enable = true;
  services.blueman.enable = true;

  # Printing
  services.printing.enable = true;

  services.minecraft-server = {
    enable = true;
    eula = true;
    openFirewall = true;
    declarative = true;
    serverProperties = {
      server-port = 25565;
      enable-lan-visibility = true;
      difficulty = "normal";
      gamemode = "survival";
      force-gamemode = true;
      max-players = 5;
      motd = "Miau!";
      allow-cheats = false;
      online-mode = false;
    };
    jvmOpts = "-Xms4092M -Xmx4092M -XX:+UseG1GC -XX:ParallelGCThreads=2 -XX:MinHeapFreeRatio=5 -XX:MaxHeapFreeRatio=10";
  };
}
