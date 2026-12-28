{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.gaming;
  moonshineUser = "seirl";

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
      dir="${config.users.users.${moonshineUser}.home}/.config/moonshine"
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
  options.my.roles.gaming = {
    enable = lib.mkEnableOption "Gaming computer";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      pkgs.wineWow64Packages.staging
      winetricks
      sway
      moonshine-enter-pin
    ];

    hardware.graphics.enable32Bit = true;
    programs.steam = {
      enable = true;
      remotePlay.openFirewall = true;
      dedicatedServer.openFirewall = true;
    };

    networking.firewall.allowedTCPPorts = [
      7777
      # Moonshine / Moonlight GameStream
      47984
      47989
      48010
    ];
    networking.firewall.allowedUDPPorts = [
      7
      9
      7777
      # Moonshine / Moonlight GameStream
      47998
      47999
      48000
      48002
      48010
    ];

    services.moonshine = {
      enable = true;
      user = moonshineUser;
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
            command = [ "${pkgs.foot}/bin/foot" "/etc/profiles/per-user/seirl/bin/wow" ];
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
    systemd.services."moonshine@${moonshineUser}".serviceConfig.ExecStartPre = lib.getExe moonshine-ensure-cert;

    services.avahi.enable = true;
    services.avahi.settings.publish = {
      disable-user-service-publishing = false;
      publish-addresses = true;
    };

    # Steam games SSL fix.
    #
    # Some games like Drawful 2 are statically linked with a version of openssl
    # which, for some reason, cannot use the bundled
    # /etc/ssl/certs/ca-certificates.crt file, but instead looks up the
    # unbundled/hashed version of the same certificate. NixOS does not provide
    # this hashed certificate by default (see discussion in
    # https://github.com/NixOS/nixpkgs/pull/303265). We work around this by
    # extracting the cacert.hashed certificates to /etc/ssl/certs, which the
    # game looks up.
    environment.etc =
      let
        hashed = "${pkgs.cacert.hashed}/etc/ssl/certs";
      in
      lib.mapAttrs'
        (name: _: {
          name = "ssl/certs/${name}";
          value = {
            source = "${hashed}/${name}";
          };
        })
        (builtins.readDir hashed);
  };
}
