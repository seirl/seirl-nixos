{ config, pkgs, lib, ... }:

let
  cfg = config.my.home.gaming;
  protonPath = pkgs.proton-ge-bin.steamcompattool;

  wowSharedPath = "${config.xdg.dataHome}/wineprograms/World of Warcraft";
  wowWinePrefix = "${config.xdg.dataHome}/wineprefixes/wow";
  wowFlavor = "retail";
  wowFlavorDir = "${wowSharedPath}/_${wowFlavor}_";
  wowAddonDir = "${wowFlavorDir}/Interface/AddOns";
  wowConfigDir = "${config.xdg.dataHome}/wow-config";
  wowConfigRepo = "seirl@koin.fr:wow-config";

  wowWtfSync = pkgs.symlinkJoin {
    name = "wow-wtf-sync";
    paths = [
      (pkgs.writers.writePython3Bin "wow-wtf-sync" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./wow-wtf-sync.py))
    ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/wow-wtf-sync \
        --prefix PATH : ${lib.makeBinPath [ pkgs.git pkgs.openssh pkgs.zenity ]} \
        --set-default SSH_ASKPASS "${pkgs.openssh-askpass}/libexec/gtk-ssh-askpass" \
        --set-default WOW_CONFIG_DIR ${lib.escapeShellArg wowConfigDir} \
        --set-default WOW_CONFIG_REPO ${lib.escapeShellArg wowConfigRepo} \
        --set-default WOW_SHARED_PATH ${lib.escapeShellArg wowSharedPath} \
        --set-default WOW_DEFAULT_FLAVOR ${lib.escapeShellArg wowFlavor}
    '';
    meta.mainProgram = "wow-wtf-sync";
  };

  bnetSharedPath = "${config.xdg.dataHome}/wineprograms/Battle.net";
  bnetWinePrefix = "${config.xdg.dataHome}/wineprefixes/battlenet";
  bnetWowPath = "${bnetWinePrefix}/drive_c/Program Files (x86)/World of Warcraft";
  bnetPath = "${bnetWinePrefix}/drive_c/Program Files (x86)/Battle.net";
  bnetConfig = "${bnetWinePrefix}/drive_c/users/steamuser/AppData/Roaming/Battle.net/Battle.net.config";

  bnetRuntimeInputs = [
    pkgs.bubblewrap
    pkgs.coreutils
    pkgs.jq
    pkgs.umu-launcher
  ];

  runBnet = exe: ''
    if [ ! -d "${bnetWinePrefix}/drive_c/windows" ]; then
      WINEPREFIX="${bnetWinePrefix}" \
        PROTONPATH="${protonPath}" \
        STORE="battlenet" \
        GAMEID="umu-default" \
        umu-run ""
    fi
    mkdir -p "${bnetSharedPath}" "${wowSharedPath}" "${bnetPath}" "${bnetWowPath}" "$(dirname "${bnetConfig}")"
    # Disable CEF hardware acceleration to avoid black screens in the Battle.net UI.
    # Battle.net Launcher.exe doesn't reliably forward Chromium flags like --disable-gpu
    # to the spawned Battle.net.exe / Helper processes, so enforce the native config setting.
    # `touch` + `jq -s` creates the config if missing/empty or updates it in place.
    touch "${bnetConfig}"
    jq -s '(.[0] // {}) | .Client.HardwareAcceleration = "false"' "${bnetConfig}" > "${bnetConfig}.tmp"
    mv "${bnetConfig}.tmp" "${bnetConfig}"
    exec bwrap \
      --dev-bind / / \
      --bind "${bnetSharedPath}" "${bnetPath}" \
      --bind "${wowSharedPath}" "${bnetWowPath}" \
      -- env \
        WINEPREFIX="${bnetWinePrefix}" \
        PROTONPATH="${protonPath}" \
        STORE="battlenet" \
        GAMEID="umu-default" \
        umu-run ${exe}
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
        ExecStart = "${lib.getExe config.programs.instawow.package} -v plugins tsm run";
        Restart = "on-failure";
        RestartSec = 30;
      };
    };

    home.packages = [
      wowWtfSync

      (pkgs.writeShellApplication {
        name = "wow";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.openssh
          pkgs.umu-launcher
          wowWtfSync
          config.programs.instawow.package
        ];
        text = ''
          trap 'exit 130' INT
          trap 'exit 143' TERM

          started_agent=0
          push_on_exit=0
          cleanup() {
            if [ "$push_on_exit" -eq 1 ]; then
              wow-wtf-sync --gui push || true
            fi
            if [ "$started_agent" -eq 1 ]; then
              ssh-agent -k >/dev/null || true
            fi
          }
          trap cleanup EXIT

          if [ -z "''${SSH_AUTH_SOCK:-}" ] || [ ! -S "''${SSH_AUTH_SOCK:-}" ]; then
            user_sock="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ssh-agent"
            if [ -S "$user_sock" ]; then
              export SSH_AUTH_SOCK="$user_sock"
            else
              eval "$(ssh-agent -s)" >/dev/null
              started_agent=1
            fi
          fi

          wow-wtf-sync --gui pull "${wowFlavor}"
          push_on_exit=1

          mkdir -p "${wowAddonDir}"
          instawow plugins sync \
            || echo "Warning: instawow sync failed, launching WoW anyway" >&2
          WINEPREFIX="${wowWinePrefix}" \
            PROTONPATH="${protonPath}" \
            GAMEID="0" \
            umu-run "${wowFlavorDir}/Wow.exe"
        '';
      })

      (pkgs.writeShellApplication {
        name = "battlenet";
        runtimeInputs = bnetRuntimeInputs;
        text = runBnet ''"${bnetPath}/Battle.net Launcher.exe"'';
      })

      (pkgs.writeShellApplication {
        name = "battlenet-setup";
        runtimeInputs = bnetRuntimeInputs ++ [ pkgs.wget ];
        text = ''
          mkdir -p "${config.xdg.cacheHome}"
          bnet_setup="${config.xdg.cacheHome}/Battle.net-Setup.exe"
          wget -O "$bnet_setup" 'https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe'
          ${runBnet ''"$bnet_setup"''}
        '';
      })
    ];
  };
}
