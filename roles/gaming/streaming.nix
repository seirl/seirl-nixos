{ config, lib, pkgs, ... }:

let
  gamingCfg = config.my.roles.gaming;
  cfg = gamingCfg.streaming;

  fontsConf = pkgs.makeFontsConf {
    fontDirectories = [ pkgs.dejavu_fonts ];
  };

  mkBoxart = name: bg1: bg2: label:
    let
      svg = pkgs.writeText "${name}-boxart.svg" ''
        <svg xmlns="http://www.w3.org/2000/svg" width="600" height="800" viewBox="0 0 600 800">
          <defs>
            <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
              <stop offset="0%" stop-color="${bg1}"/>
              <stop offset="100%" stop-color="${bg2}"/>
            </linearGradient>
          </defs>
          <rect width="600" height="800" fill="url(#bg)"/>
          <rect x="24" y="24" width="552" height="752" rx="20" fill="none" stroke="rgba(255,255,255,0.18)" stroke-width="3"/>
          <text x="300" y="420" text-anchor="middle" font-family="DejaVu Sans" font-size="46" font-weight="bold" fill="#ffffff">${label}</text>
        </svg>
      '';
    in
    pkgs.runCommand "${name}-boxart.png"
      {
        nativeBuildInputs = [ pkgs.librsvg ];
      } ''
      FONTCONFIG_FILE=${fontsConf} rsvg-convert -w 600 -h 800 ${svg} -o $out
    '';

  moonshine-enter-pin = pkgs.writeShellApplication {
    name = "moonshine-enter-pin";
    runtimeInputs = [ pkgs.curl ];
    text = ''
      host="''${MOONSHINE_URL:-http://localhost:47989}"
      pin="''${1:-}"
      if [ -z "$pin" ]; then
        read -rp "PIN: " pin
      fi
      args=(--data-urlencode "pin=$pin")
      if [ -n "''${2:-}" ]; then
        args+=(--data-urlencode "uniqueid=$2")
      fi
      # Omit uniqueid by default so Moonshine matches the pending pairing request regardless of client ID
      curl --fail-with-body -sS -X POST "''${args[@]}" "$host/submit-pin"
      echo ""
    '';
  };

  moonshine-ensure-cert = pkgs.writeShellApplication {
    name = "moonshine-ensure-cert";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.openssl
    ];
    text = ''
      dir="${config.users.users.${gamingCfg.user}.home}/.config/moonshine"
      cert="$dir/cert.pem"
      key="$dir/key.pem"
      if [ -f "$cert" ] && [ -f "$key" ]; then
        cert_text=$(openssl x509 -in "$cert" -noout -text 2>/dev/null || true)
        if [ -n "$cert_text" ] && [[ "$cert_text" != *"CA:TRUE"* ]]; then
          exit 0
        fi
      fi
      mkdir -p "$dir"
      rm -f "$key" "$cert"
      umask 077
      # moonlight-web-stream 3.1+ (rustls) rejects Moonshine's auto-generated CA:TRUE cert with CaUsedAsEndEntity
      openssl req -x509 -newkey rsa:2048 -keyout "$key" -out "$cert" \
        -days 3650 -nodes -subj '/CN=Moonshine' \
        -addext 'basicConstraints=critical,CA:FALSE' \
        -addext 'subjectAltName=IP:127.0.0.1,DNS:localhost'
    '';
  };

  steam-shutdown-if-running = pkgs.writeShellApplication {
    name = "steam-shutdown-if-running";
    runtimeInputs = [ pkgs.steam pkgs.procps ];
    text = ''
      if pgrep -x steam >/dev/null; then
        steam -shutdown || true
        for _ in $(seq 1 50); do
          pgrep -x steam >/dev/null || break
          sleep 0.2
        done
      fi
    '';
  };
in
{
  options.my.roles.gaming.streaming = {
    enable = lib.mkEnableOption "Moonshine game streaming";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      sway
      moonshine-enter-pin
    ];

    networking.firewall.allowedTCPPorts = [
      # Moonshine / Moonlight GameStream
      47984
      47989
      48010
    ];
    networking.firewall.allowedUDPPorts = [
      7
      9
      # Moonshine / Moonlight GameStream
      47998
      47999
      48000
      48002
      48010
    ];

    services.moonshine = {
      enable = true;
      user = gamingCfg.user;
      settings = {
        name = config.networking.hostName;
        stream.video = {
          max_packet_size = 1200;
          rate_control = "vbr";
        };
        application = [
          {
            title = "Steam";
            pre_command = [ [ "${steam-shutdown-if-running}/bin/steam-shutdown-if-running" ] ];
            command = [ "${pkgs.steam}/bin/steam" ];
            boxart = "${mkBoxart "steam" "#1b2838" "#2a475e" "Steam"}";
          }
          {
            title = "Steam Big Picture";
            pre_command = [ [ "${steam-shutdown-if-running}/bin/steam-shutdown-if-running" ] ];
            command = [ "${pkgs.steam}/bin/steam" "-steamos3" "steam://open/bigpicture" ];
            steam_integration = true;
            boxart = "${mkBoxart "steam-big-picture" "#1b2838" "#4c6b22" "Steam Big Picture"}";
          }
          {
            title = "World of Warcraft";
            command = [ "${pkgs.foot}/bin/foot" "/etc/profiles/per-user/${gamingCfg.user}/bin/wow" ];
            stderr = "journal";
            boxart = "${mkBoxart "wow" "#1c2436" "#7a5c1e" "World of Warcraft"}";
          }
          {
            title = "Desktop";
            command = [ "${pkgs.sway}/bin/sway" "--unsupported-gpu" ];
            boxart = "${mkBoxart "desktop" "#1e293b" "#334155" "Desktop"}";
          }
        ];
      };
    };
    systemd.services."moonshine@${gamingCfg.user}".serviceConfig.ExecStartPre = lib.getExe moonshine-ensure-cert;

    services.avahi.enable = true;
    services.avahi.settings.publish = {
      disable-user-service-publishing = false;
      publish-addresses = true;
    };
  };
}
