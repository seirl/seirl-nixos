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
          pkgs.instawowPlugins.sync
          pkgs.instawowPlugins.tsm
        ];
      });
      profiles.__default__ = {
        gameFlavor = wowFlavor;
        addonDir = wowAddonDir;
        addons = [
          "curse:all-the-things"
          "curse:angleur"
          "curse:angry-keystones"
          "curse:announce-interrupts"
          "curse:bank-stack"
          "curse:battle_pet_breedid"
          "curse:better-bags"
          "curse:betterbags-boe-boa"
          "curse:betterbags-dragonfligh-reputation-insignia"
          "curse:betterbags-hearthstones"
          "curse:better-fishing"
          "curse:blizzard-nameplates-threat"
          "curse:bug-grabber"
          "curse:bugsack"
          "curse:cancel-pet-fight"
          "curse:can-i-mog-it"
          "curse:collectionshop"
          "curse:dbm-vanilla"
          "curse:deadly-boss-mods"
          "curse:deadly-boss-mods-cataclysm-mods"
          "curse:deadly-boss-mods-dbm-bfa"
          "curse:deadly-boss-mods-dbm-legion"
          "curse:deadly-boss-mods-mop"
          "curse:deadly-boss-mods-wod"
          "curse:deadly-boss-mods-wotlk"
          "curse:details"
          "curse:fishingbuddy#any_release_type"
          "curse:garrisoncommander"
          "curse:groupfinderflags"
          "curse:gtfo"
          "curse:handynotes"
          "curse:handynotes-battle-for-azeroth"
          "curse:handynotes-dragonflight"
          "curse:handynotes_higherdimensional"
          "curse:handynotes-scourge-invasion-of-shadowlands"
          "curse:handynotes-shadowlands"
          "curse:handynotes-timeless-isle"
          "curse:hidingbar"
          "curse:instance-achievement-tracker"
          "curse:itemlinklevel"
          "curse:legion-remix-helper"
          "curse:ls-toasts"
          "curse:master-plan"
          "curse:method-raid-tools"
          "curse:minimap-alert"
          "curse:mythic-dungeon-tools"
          "curse:narcissus"
          "curse:omni-cc"
          "curse:orderhallcommander"
          "curse:paste"
          "curse:persolootroll"
          "curse:pet-battle-scripts"
          "curse:pettracker"
          "curse:plumber"
          "curse:quest-automation"
          "curse:raiderio"
          "curse:rarescanner"
          "curse:rare-share"
          "curse:rarity"
          "curse:rematch"
          "curse:rematch-tsmpetvalues"
          "curse:saved_instances"
          "curse:simple-armory"
          "curse:simulationcraft"
          "curse:tomtom"
          "curse:ultrasquirt"
          "curse:vendor"
          "curse:venture-plan"
          "curse:war-plan"
          "curse:weakauras-2"
          "curse:world-quest-tracker"
          "curse:wqachievements"
          "tsm:tradeskillmaster"
          "tsm:tradeskillmaster_apphelper"
        ];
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

    home.packages = [
      (pkgs.writeShellScriptBin "wow" ''
        set -e
        ${wowBackupScript}
        mkdir -p "${wowAddonDir}"
        ${config.programs.instawow.package}/bin/instawow plugins sync \
          || echo "Warning: instawow sync failed, launching WoW anyway" >&2
        cleanup() {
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
    ];
  };
}
