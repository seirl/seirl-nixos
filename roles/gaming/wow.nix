{ config, lib, pkgs, ... }:

let
  gamingCfg = config.my.roles.gaming;
  cfg = gamingCfg.wow;
  userHome = config.users.users.${gamingCfg.user}.home;

  wowFlavor = "retail";
  wowScreenshotsDir = "${userHome}/.local/share/wineprograms/World of Warcraft/_${wowFlavor}_/Screenshots";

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
in
{
  options.my.roles.gaming.wow = {
    enable = lib.mkEnableOption "World of Warcraft backups";
  };

  config = lib.mkIf cfg.enable {
    # Decrypt instawow secrets at the system level (/run/secrets/...) instead of
    # Home Manager's /run/user/<uid>/secrets.d, which Moonshine's bwrap sandbox hides.
    sops.secrets."instawow/access_tokens" = {
      sopsFile = ../../secrets/seirl.yaml;
      owner = gamingCfg.user;
      mode = "0400";
    };
    sops.secrets."instawow/tsm_credentials" = {
      sopsFile = ../../secrets/seirl.yaml;
      owner = gamingCfg.user;
      mode = "0400";
    };

    environment.systemPackages = lib.optionals config.my.roles.backup.enable [
      (pkgs.writeShellScriptBin "wow-screenshots-sync" ''
        exec ${pkgs.systemd}/bin/systemctl start backup-assets-wow-screenshots.service
      '')
    ];

    my.roles.backup.assets.wow-screenshots = {
      user = gamingCfg.user;
      path = wowScreenshotsDir;
      conditionPathIsDirectory = wowScreenshotsDir;
      backupPrepareCommand = lib.getExe wowShardScreenshots;
    };
  };
}
