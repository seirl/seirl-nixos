{ config, pkgs, lib, ... }:

let
  cfg = config.my.home.gaming;
  umuRun = "${pkgs.umu-launcher}/bin/umu-run";
  protonPath = pkgs.proton-ge-bin.steamcompattool;

  wowSharedPath = "${config.xdg.dataHome}/wineprograms/World of Warcraft";
  wowWinePrefix = "${config.xdg.dataHome}/wineprefixes/wow";
  wowFlavor = "retail";
  wowAddonDir = "${wowSharedPath}/_${wowFlavor}_/Interface/AddOns";
  wowScreenshotsDir = "${wowSharedPath}/_${wowFlavor}_/Screenshots";
  wowScreenshotsGdriveFolderId = "1K-gemWIgIdbTrYJm9EDCdDSge3MKEosu";
  wowBackupScript = "${config.home.homeDirectory}/wow-config/sync.sh";

  wowShardScreenshots = pkgs.writeShellApplication {
    name = "wow-shard-screenshots";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      shopt -s nullglob
      for f in "${wowScreenshotsDir}"/WoWScrnShot_[0-9][0-9][0-9][0-9][0-9][0-9]_*.*; do
        [ -f "$f" ] || continue
        d="''${f##*/WoWScrnShot_}"
        year="20''${d:4:2}"
        mkdir -p "${wowScreenshotsDir}/$year"
        mv -nv "$f" "${wowScreenshotsDir}/$year/"
      done
    '';
  };

  bnetSharedPath = "${config.xdg.dataHome}/wineprograms/Battle.net";
  bnetWinePrefix = "${config.xdg.dataHome}/wineprefixes/battlenet";
  bnetWowPath = "${bnetWinePrefix}/drive_c/Program Files (x86)/World of Warcraft";
  bnetPath = "${bnetWinePrefix}/drive_c/Program Files (x86)/Battle.net";
  bnetConfig = "${bnetWinePrefix}/drive_c/users/steamuser/AppData/Roaming/Battle.net/Battle.net.config";

  runBnet = exe: ''
    set -e
    if [ ! -d "${bnetWinePrefix}/drive_c/windows" ]; then
      WINEPREFIX="${bnetWinePrefix}" \
        PROTONPATH="${protonPath}" \
        STORE="battlenet" \
        GAMEID="umu-default" \
        ${umuRun} ""
    fi
    mkdir -p "${bnetSharedPath}" "${wowSharedPath}" "${bnetPath}" "${bnetWowPath}" "$(dirname "${bnetConfig}")"
    # Disable CEF hardware acceleration to avoid black screens in the Battle.net UI.
    # Battle.net Launcher.exe doesn't reliably forward Chromium flags like --disable-gpu
    # to the spawned Battle.net.exe / Helper processes, so enforce the native config setting.
    # `touch` + `jq -s` creates the config if missing/empty or updates it in place.
    touch "${bnetConfig}"
    ${pkgs.jq}/bin/jq -s '(.[0] // {}) | .Client.HardwareAcceleration = "false"' "${bnetConfig}" > "${bnetConfig}.tmp"
    mv "${bnetConfig}.tmp" "${bnetConfig}"
    exec ${pkgs.bubblewrap}/bin/bwrap \
      --dev-bind / / \
      --bind "${bnetSharedPath}" "${bnetPath}" \
      --bind "${wowSharedPath}" "${bnetWowPath}" \
      -- env \
        WINEPREFIX="${bnetWinePrefix}" \
        PROTONPATH="${protonPath}" \
        STORE="battlenet" \
        GAMEID="umu-default" \
        ${umuRun} ${exe}
  '';
in
{
  options = {
    my.home.gaming.enable = lib.mkEnableOption "Gaming profile";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.home.rclone.enable;
        message = "my.home.gaming requires my.home.rclone.enable = true for WoW screenshot uploads.";
      }
    ];

    sops.secrets."instawow/access_tokens" = {
      path = "${config.xdg.configHome}/instawow/access_tokens.json";
    };
    sops.secrets."instawow/tsm_credentials" = {
      path = (
        "${config.xdg.configHome}/instawow/plugins/instawow_tsm/credentials.json"
      );
    };
    programs.instawow = {
      enable = true;
      package = (pkgs.instawow.override {
        plugins = [
          pkgs.instawowPlugins.tsm
        ];
      });
      profiles.__default__ = {
        gameFlavor = wowFlavor;
        addonDir = wowAddonDir;
      };
      credsPath = config.sops.secrets."instawow/access_tokens".path;
    };

    systemd.user.services.instawow-tsm = {
      Unit = {
        Description = "Instawow TSM updater service";
        After = [ "sops-nix.service" ];
      };
      Install.WantedBy = [ "default.target" ];
      Service = {
        ExecStart = (
          "${config.programs.instawow.package}/bin/instawow -v plugins tsm run"
        );
        Restart = "on-failure";
        RestartSec = 30;
      };
    };

    systemd.user.services.wow-screenshots-sync = {
      Unit = {
        Description = "Organize and upload WoW screenshots to Google Drive";
        After = [ "network-online.target" "sops-nix.service" ];
        ConditionPathIsDirectory = wowScreenshotsDir;
      };
      Service = {
        Type = "oneshot";
        ExecStartPre = lib.getExe wowShardScreenshots;
        ExecStart = "${config.programs.rclone.package}/bin/rclone copy -v \"${wowScreenshotsDir}\" gdrive,root_folder_id=${wowScreenshotsGdriveFolderId}:";
      };
    };

    systemd.user.timers.wow-screenshots-sync = {
      Unit = {
        Description = "Periodically upload WoW screenshots to Google Drive";
      };
      Timer = {
        OnCalendar = "*:00/30:00";
        RandomizedDelaySec = "2m";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };

    home.packages = [
      (pkgs.writeShellScriptBin "wow-screenshots-sync" ''
        exec ${pkgs.systemd}/bin/systemctl --user start wow-screenshots-sync.service
      '')

      (pkgs.writeShellScriptBin "wow" ''
        set -e
        ${wowBackupScript}
        cleanup() {
          ${pkgs.systemd}/bin/systemctl --user start --no-block wow-screenshots-sync.service || true
          ${wowBackupScript}
        }
        trap cleanup EXIT INT TERM
        WINEPREFIX="${wowWinePrefix}" \
          PROTONPATH="${protonPath}" \
          GAMEID="0" \
          ${umuRun} "${wowSharedPath}/_${wowFlavor}_/Wow.exe"
      '')

      (pkgs.writeShellScriptBin "battlenet" (runBnet ''"${bnetPath}/Battle.net Launcher.exe"''))

      (pkgs.writeShellScriptBin "battlenet-setup" ''
        set -e
        mkdir -p "${config.xdg.cacheHome}"
        bnet_setup="${config.xdg.cacheHome}/Battle.net-Setup.exe"
        ${pkgs.wget}/bin/wget -O "$bnet_setup" 'https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe'
        ${runBnet ''"$bnet_setup"''}
      '')

      (pkgs.writeShellScriptBin "satisfactory" ''
        ${lib.getExe pkgs.steam} steam://rungameid/526870
      '')
    ];
  };
}
