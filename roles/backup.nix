{ config, lib, pkgs, utils, ... }:

let
  cfg = config.my.roles.backup;
  hostName = config.networking.hostName;
  pgPackage = config.services.postgresql.package;

  targets = {
    gdrive = rec {
      resticRootFolderId = "1sIaDWYuFulfM8_Euqakp5fruoM1j_B_5";
      assetsRootFolderId = "1P79KscjASjyhAz9O9Wa2xqCRqj-Ntw6v";
      mkResticRepository = name:
        "rclone:gdrive,root_folder_id=${resticRootFolderId}:${name}/${hostName}";
      mkAssetsDestination = name:
        "gdrive,root_folder_id=${assetsRootFolderId}:${name}";
      passwordFile = config.sops.secrets."backup/restic-password".path;
      rcloneConfigFile = config.sops.templates."backup-rclone.conf".path;
      extraPath = [ pkgs.rclone ];
    };
  };

  usesTarget = t:
    lib.any (job: job.target == t) (lib.attrValues cfg.restic ++ lib.attrValues cfg.assets);

  commonJobOptions = {
    target = lib.mkOption {
      type = lib.types.enum (lib.attrNames targets);
      default = "gdrive";
      description = "Backup destination target.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "root";
      description = "System user to run the backup service as.";
    };

    conditionPathIsDirectory = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Skip cleanly if this directory does not exist (systemd ConditionPathIsDirectory).";
    };

    after = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Systemd units to order this backup service after.";
    };

    requires = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Systemd units required by this backup service.";
    };

    backupPrepareCommand = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Shell commands to run before starting the backup (runs in preStart with set -euo pipefail; PrivateTmp /var/tmp is shared with the backup).";
    };

    backupCleanupCommand = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Shell commands to run after the backup finishes (runs in postStop, even on failure).";
    };

    timerConfig = lib.mkOption {
      type = lib.types.nullOr (lib.types.attrsOf lib.types.anything);
      default = {
        OnCalendar = "03:00:00";
        RandomizedDelaySec = "30m";
        Persistent = true;
      };
      description = "systemd timer configuration for the backup job.";
    };
  };

  resticJobSubmodule = { config, ... }:
    let
      pgDumpDir = "/var/tmp/postgresql";
      hasPgDbs = config.postgresqlDatabases != [ ];
    in
    {
      options = commonJobOptions // {
        workingDirectory = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "WorkingDirectory for the backup systemd service.";
        };

        paths = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Filesystem paths to include in the backup.";
        };

        exclude = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Patterns to exclude from the backup.";
        };

        extraBackupArgs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Extra arguments passed to restic backup.";
        };

        postgresqlDatabases = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "PostgreSQL databases to dump (custom format, uncompressed) before backing up.";
        };

        pruneOpts = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "--keep-daily 7"
            "--keep-weekly 4"
            "--keep-monthly 12"
            "--keep-yearly 2"
          ];
          description = "Restic forget/prune retention policy.";
        };
      };

      config = lib.mkIf hasPgDbs {
        paths = map (db: "${pgDumpDir}/${db}.dump") config.postgresqlDatabases;
        after = [ "postgresql.service" ];
        requires = [ "postgresql.service" ];

        backupPrepareCommand = ''
          ${pkgs.coreutils}/bin/install -d -m 0700 ${lib.escapeShellArg pgDumpDir}
          ${lib.concatMapStringsSep "\n" (db: ''
            ${pkgs.util-linux}/bin/runuser -u postgres -- \
              ${pgPackage}/bin/pg_dump --format=custom --compress=0 ${lib.escapeShellArg db} \
              > ${lib.escapeShellArg pgDumpDir}/${lib.escapeShellArg db}.dump
          '') config.postgresqlDatabases}
        '';
      };
    };

  assetsJobSubmodule = {
    options = commonJobOptions // {
      path = lib.mkOption {
        type = lib.types.str;
        description = "Local directory to copy assets from.";
      };
    };
  };

  mkRcloneConfPrepare = rcloneConfigFile:
    lib.optional (rcloneConfigFile != null)
      "${pkgs.coreutils}/bin/install -m 0600 ${lib.escapeShellArg rcloneConfigFile} /tmp/rclone.conf";

  mkResticBackup = name: job:
    let
      targetCfg = targets.${job.target};
      rcloneConfigFile = targetCfg.rcloneConfigFile or null;
      prepareSteps =
        mkRcloneConfPrepare rcloneConfigFile
        ++ lib.optional (job.backupPrepareCommand != "") job.backupPrepareCommand;
    in
    {
      initialize = true;
      repository = targetCfg.mkResticRepository name;
      inherit (job) user paths exclude extraBackupArgs timerConfig pruneOpts;
      passwordFile = targetCfg.passwordFile;
      inherit rcloneConfigFile;

      backupPrepareCommand =
        if prepareSteps != [ ] then ''
          #!${pkgs.runtimeShell}
          set -euo pipefail
          ${lib.concatStringsSep "\n" prepareSteps}
        '' else null;

      backupCleanupCommand =
        if job.backupCleanupCommand != "" then ''
          #!${pkgs.runtimeShell}
          ${job.backupCleanupCommand}
        '' else null;
    };

  retryUnitConfig = {
    StartLimitBurst = 3;
    StartLimitIntervalSec = "10m";
  };

  retryServiceConfig = {
    Restart = "on-failure";
    RestartSec = "2m";
  };

  mkResticSystemdService = name: job:
    let
      targetCfg = targets.${job.target};
      rcloneConfigFile = targetCfg.rcloneConfigFile or null;
    in
    lib.nameValuePair "restic-backups-${name}" {
      path = targetCfg.extraPath or [ ];
      inherit (job) after requires;
      unitConfig =
        retryUnitConfig
        // lib.optionalAttrs (job.conditionPathIsDirectory != null) {
          ConditionPathIsDirectory = job.conditionPathIsDirectory;
        };
      serviceConfig =
        retryServiceConfig
        // lib.optionalAttrs (rcloneConfigFile != null)
          {
            # Override RCLONE_CONFIG in systemd only (serviceConfig is emitted after
            # environment) so the service writes OAuth refreshes to PrivateTmp while
            # the restic-<name> CLI wrapper keeps reading the sops template directly.
            Environment = [ "RCLONE_CONFIG=/tmp/rclone.conf" ];
          }
        // lib.optionalAttrs (job.user != "root") {
          SupplementaryGroups = [ "backup" ];
        }
        // lib.optionalAttrs (job.workingDirectory != null) {
          WorkingDirectory = job.workingDirectory;
        };
    };

  mkAssetsSystemdService = name: job:
    let
      targetCfg = targets.${job.target};
      rcloneConfigFile = targetCfg.rcloneConfigFile or null;
      preStartSteps =
        mkRcloneConfPrepare rcloneConfigFile
        ++ lib.optional (job.backupPrepareCommand != "") job.backupPrepareCommand;
    in
    lib.nameValuePair "backup-assets-${name}" ({
      description = "Copy ${name} assets to ${job.target}";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ] ++ job.after;
      inherit (job) requires;
      restartIfChanged = false;
      environment = lib.optionalAttrs (rcloneConfigFile != null) {
        RCLONE_CONFIG = "/tmp/rclone.conf";
      };
      unitConfig =
        retryUnitConfig
          // lib.optionalAttrs (job.conditionPathIsDirectory != null) {
          ConditionPathIsDirectory = job.conditionPathIsDirectory;
        };
      serviceConfig =
        retryServiceConfig
          // {
          Type = "oneshot";
          User = job.user;
          PrivateTmp = true;
          ExecStart = utils.escapeSystemdExecArgs [
            "${pkgs.rclone}/bin/rclone"
            "copy"
            "-v"
            "--ignore-existing"
            job.path
            (targetCfg.mkAssetsDestination name)
          ];
        }
          // lib.optionalAttrs (job.user != "root") {
          SupplementaryGroups = [ "backup" ];
        };
    }
    // lib.optionalAttrs (preStartSteps != [ ]) {
      preStart = ''
        set -euo pipefail
        ${lib.concatStringsSep "\n" preStartSteps}
      '';
    }
    // lib.optionalAttrs (job.backupCleanupCommand != "") {
      postStop = job.backupCleanupCommand;
    });

  mkAssetsSystemdTimer = name: job:
    lib.nameValuePair "backup-assets-${name}" {
      description = "Periodically copy ${name} assets to ${job.target}";
      wantedBy = [ "timers.target" ];
      inherit (job) timerConfig;
    };

  nonRootJobUnits =
    lib.mapAttrsToList (name: job: { unit = "restic-backups-${name}.service"; inherit (job) user; })
      (lib.filterAttrs (_: job: job.user != "root") cfg.restic)
    ++ lib.mapAttrsToList (name: job: { unit = "backup-assets-${name}.service"; inherit (job) user; })
      (lib.filterAttrs (_: job: job.user != "root") cfg.assets);
in
{
  options.my.roles.backup = {
    enable = lib.mkEnableOption "Automated backups (restic snapshots and append-only assets)";

    restic = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule resticJobSubmodule);
      default = { };
      description = "Named restic backup jobs.";
    };

    assets = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule assetsJobSubmodule);
      default = { };
      description = "Named append-only asset copy jobs (rclone copy --ignore-existing).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = lib.flatten (lib.mapAttrsToList
      (name: job:
        let
          hasPgDbs = job.postgresqlDatabases != [ ];
        in
        [
          {
            assertion = !hasPgDbs || config.services.postgresql.enable;
            message = "my.roles.backup.restic.${name}.postgresqlDatabases is non-empty, but services.postgresql.enable is false.";
          }
          {
            assertion = !hasPgDbs || job.user == "root";
            message = "my.roles.backup.restic.${name}.postgresqlDatabases requires user = \"root\".";
          }
        ])
      cfg.restic);

    users.groups.backup = { };

    sops.secrets = lib.mkIf (usesTarget "gdrive") {
      "backup/restic-password" = {
        group = "backup";
        mode = "0440";
      };
      "gdrive/client_id" = { };
      "gdrive/client_secret" = { };
      "backup/gdrive_token" = { };
    };

    sops.templates."backup-rclone.conf" = lib.mkIf (usesTarget "gdrive") {
      group = "backup";
      mode = "0440";
      content = ''
        [gdrive]
        type = drive
        scope = drive.file
        client_id = ${config.sops.placeholder."gdrive/client_id"}
        client_secret = ${config.sops.placeholder."gdrive/client_secret"}
        token = ${config.sops.placeholder."backup/gdrive_token"}
      '';
    };

    services.restic.backups = lib.mapAttrs mkResticBackup cfg.restic;
    systemd.services =
      lib.mapAttrs' mkResticSystemdService cfg.restic
      // lib.mapAttrs' mkAssetsSystemdService cfg.assets;
    systemd.timers = lib.mapAttrs' mkAssetsSystemdTimer
      (lib.filterAttrs (_: job: job.timerConfig != null) cfg.assets);

    security.polkit = lib.mkIf (nonRootJobUnits != [ ]) {
      enable = true;
      extraConfig =
        let
          allowedChecks = lib.concatMapStringsSep "\n"
            (entry: "  if (subject.user === ${builtins.toJSON entry.user} && unit === ${builtins.toJSON entry.unit}) return polkit.Result.YES;")
            nonRootJobUnits;
        in
        ''
          polkit.addRule(function(action, subject) {
            if (action.id !== "org.freedesktop.systemd1.manage-units") return;
            var unit = action.lookup("unit");
          ${allowedChecks}
          });
        '';
    };
  };
}
