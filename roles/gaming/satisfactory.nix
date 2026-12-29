{ config, lib, pkgs, ... }:

let
  gamingCfg = config.my.roles.gaming;
  cfg = gamingCfg.satisfactory;
  userHome = config.users.users.${gamingCfg.user}.home;

  satisfactorySteamAppId = "526870";
  satisfactoryPrefix = "${userHome}/.local/share/Steam/steamapps/compatdata/${satisfactorySteamAppId}/pfx";
  satisfactoryScreenshotsDir = "${satisfactoryPrefix}/drive_c/users/steamuser/Documents/My Games/FactoryGame/Screenshots";
  satisfactorySavedDir = "${satisfactoryPrefix}/drive_c/users/steamuser/AppData/Local/FactoryGame/Saved";
  satisfactorySavesDir = "${satisfactorySavedDir}/SaveGames";

  # Stage only the newest rotating autosave per session into a sibling directory
  # outside SaveGames (preserving mtime and skipping unchanged copies so restic's
  # --skip-if-unchanged stays idle when Satisfactory isn't played).
  satisfactoryStageLatestAutosaves = pkgs.writers.writePython3Bin "satisfactory-stage-latest-autosaves" { } ''
    import os
    import shutil
    import sys
    from pathlib import Path

    saved = Path(sys.argv[1])
    save_games = saved / "SaveGames"
    latest = {}
    for p in save_games.rglob("*_autosave_*.sav"):
        session = p.name.rsplit("_autosave_", 1)[0]
        key = p.relative_to(save_games).parent / f"{session}.sav"
        prev = latest.get(key)
        if prev is None or p.stat().st_mtime_ns > prev.stat().st_mtime_ns:
            latest[key] = p

    out = saved / "BackupAutosaves"
    out.mkdir(exist_ok=True)
    for key, src in latest.items():
        dst = out / key
        if not dst.exists() or src.stat().st_mtime_ns != dst.stat().st_mtime_ns:
            dst.parent.mkdir(parents=True, exist_ok=True)
            tmp = dst.with_suffix(".sav.tmp")
            shutil.copy2(src, tmp)
            os.replace(tmp, dst)
  '';
in
{
  options.my.roles.gaming.satisfactory = {
    enable = lib.mkEnableOption "Satisfactory ports and backups";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optionals config.my.roles.backup.enable [
      (pkgs.writeShellScriptBin "satisfactory-screenshots-sync" ''
        exec ${pkgs.systemd}/bin/systemctl start backup-assets-satisfactory-screenshots.service
      '')
    ];

    networking.firewall.allowedTCPPorts = [ 7777 ];
    networking.firewall.allowedUDPPorts = [ 7777 ];

    my.roles.backup.assets.satisfactory-screenshots = {
      user = gamingCfg.user;
      path = satisfactoryScreenshotsDir;
      conditionPathIsDirectory = satisfactoryScreenshotsDir;
    };

    my.roles.backup.restic.satisfactory-saves = {
      user = gamingCfg.user;
      conditionPathIsDirectory = satisfactorySavesDir;
      workingDirectory = satisfactorySavedDir;
      paths = [
        "SaveGames"
        "BackupAutosaves"
      ];
      exclude = [
        "*_autosave_*.sav"
      ];
      extraBackupArgs = [
        "--skip-if-unchanged"
      ];
      pruneOpts = [
        "--keep-last 15"
        "--keep-daily 20"
        "--keep-monthly 12"
        "--keep-yearly 2"
      ];
      backupPrepareCommand = "${lib.getExe satisfactoryStageLatestAutosaves} ${lib.escapeShellArg satisfactorySavedDir}";
    };
  };
}
