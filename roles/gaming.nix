{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.gaming;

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
    runtimeInputs = [ pkgs.curl pkgs.gnused ];
    text = ''
      host="''${MOONSHINE_URL:-http://localhost:47989}"
      uniqueid=$(curl -fsS "$host/pin" | sed -n 's/.*id="uniqueid-value">\([^<]*\)<.*/\1/p')
      if [ -z "$uniqueid" ] || [ "$uniqueid" = "{{UNIQUE_ID}}" ]; then
        echo "No pending pairing request at $host/pin" >&2
        exit 1
      fi
      pin="''${1:-}"
      if [ -z "$pin" ]; then
        read -rp "PIN (uniqueid=$uniqueid): " pin
      fi
      curl -fsS -X POST --data-urlencode "uniqueid=$uniqueid" --data-urlencode "pin=$pin" "$host/submit-pin"
      echo "Paired."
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
      user = "seirl";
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
            boxart = "${mkBoxart "wow" "#1c2436" "#7a5c1e" "World of Warcraft"}";
          }
          {
            title = "Desktop";
            command = [ "${pkgs.sway}/bin/sway" "--unsupported-gpu" "-c" "/home/seirl/.config/sway/moonshine.conf" ];
            boxart = "${mkBoxart "desktop" "#1e293b" "#334155" "Desktop"}";
          }
        ];
      };
    };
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
