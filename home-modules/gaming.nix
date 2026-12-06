{ config, pkgs, lib, ... }:

let
  cfg = config.my.home.gaming;
  umuRun = "${pkgs.umu-launcher}/bin/umu-run";
  protonPath = pkgs.proton-ge-bin.steamcompattool;

  wowSharedPath = "${config.xdg.dataHome}/wineprograms/World of Warcraft";
  wowWinePrefix = "${config.xdg.dataHome}/wineprefixes/wow";
  wowFlavor = "retail";
  wowAddonDir = "${wowSharedPath}/_${wowFlavor}_/Interface/AddOns";
  wowBackupScript = "${config.home.homeDirectory}/wow-config/sync.sh";

  bnetSharedPath = "${config.xdg.dataHome}/wineprograms/Battle.net";
  bnetWinePrefix = "${config.xdg.dataHome}/wineprefixes/battlenet";
  bnetWowPath = "${bnetWinePrefix}/drive_c/Program Files (x86)/World of Warcraft";
  bnetPath = "${bnetWinePrefix}/drive_c/Program Files (x86)/Battle.net";

  runBnet = exe: ''
    set -e
    if [ ! -d "${bnetWinePrefix}/drive_c/windows" ]; then
      WINEPREFIX="${bnetWinePrefix}" \
        PROTONPATH="${protonPath}" \
        STORE="battlenet" \
        GAMEID="umu-default" \
        ${umuRun} ""
    fi
    mkdir -p "${bnetSharedPath}" "${wowSharedPath}" "$(dirname "${bnetPath}")" "${bnetWowPath}"
    ln -sfn "${bnetSharedPath}" "${bnetPath}"
    exec ${pkgs.bubblewrap}/bin/bwrap \
      --dev-bind / / \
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
          pkgs.instawowPlugins.megazygor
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
      Install.WantedBy = [ "graphical-session.target" ];
      Service = {
        ExecStart = (
          "${config.programs.instawow.package}/bin/instawow -v plugins tsm run"
        );
        Restart = "on-failure";
        RestartSec = 30;
      };
    };

    home.packages = [
      (pkgs.writeShellScriptBin "wow" ''
        set -e
        ${wowBackupScript}
        trap '${wowBackupScript}' EXIT INT TERM
        WINEPREFIX="${wowWinePrefix}" \
          PROTONPATH="${protonPath}" \
          GAMEID="0" \
          ${umuRun} "${wowSharedPath}/_${wowFlavor}_/Wow.exe"
      '')

      (pkgs.writeShellScriptBin "battlenet" (runBnet ''"${bnetPath}/Battle.net Launcher.exe" --disable-gpu''))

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
