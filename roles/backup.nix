{ config, lib, pkgs, fleet, ... }:

let
  cfg = config.my.roles.backup;
  hostName = config.networking.hostName;
  pgPackage = config.services.postgresql.package;

  targets = {
    gdrive = {
      mkRepository = name: "rclone:gdrive:${name}/${hostName}";
      passwordFile = config.sops.secrets."backup/restic-password".path;
      rcloneConfigFile = config.sops.templates."backup-rclone.conf".path;
      extraPath = [ pkgs.rclone ];
    };
  };

  usesTarget = t: lib.any (job: job.target == t) (lib.attrValues cfg.restic);

  resticJobSubmodule = { name, config, ... }:
    let
      pgDumpDir = "/var/tmp/postgresql";
      hasPgDbs = config.postgresqlDatabases != [ ];
    in
    {
      options = {
        target = lib.mkOption {
          type = lib.types.enum (lib.attrNames targets);
          default = "gdrive";
          description = "Backup destination target.";
        };

        repository = lib.mkOption {
          type = lib.types.str;
          default = targets.${config.target}.mkRepository name;
          description = "Restic repository URL (defaults to the target's naming convention).";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "root";
          description = "System user to run the backup service as.";
        };

        workingDirectory = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "WorkingDirectory for the backup systemd service.";
        };

        conditionPathIsDirectory = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Skip the backup cleanly if this directory does not exist (systemd ConditionPathIsDirectory).";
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

        postgresqlDatabases = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "PostgreSQL databases to dump (custom format, uncompressed) before backing up.";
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
          ${pkgs.coreutils}/bin/rm -f ${lib.escapeShellArg pgDumpDir}/*.dump ${lib.escapeShellArg pgDumpDir}/*.dump.tmp
          ${lib.concatMapStringsSep "\n" (db: ''
            ${pkgs.util-linux}/bin/runuser -u postgres -- \
              ${pgPackage}/bin/pg_dump \
              --format=custom \
              --compress=0 \
              ${lib.escapeShellArg db} \
              > ${lib.escapeShellArg pgDumpDir}/${lib.escapeShellArg db}.dump.tmp
            ${pkgs.coreutils}/bin/mv \
              ${lib.escapeShellArg pgDumpDir}/${lib.escapeShellArg db}.dump.tmp \
              ${lib.escapeShellArg pgDumpDir}/${lib.escapeShellArg db}.dump
          '') config.postgresqlDatabases}
        '';

        backupCleanupCommand = ''
          ${pkgs.coreutils}/bin/rm -f ${lib.escapeShellArg pgDumpDir}/*.dump ${lib.escapeShellArg pgDumpDir}/*.dump.tmp
        '';
      };
    };

  mkResticBackup = name: job:
    let
      targetCfg = targets.${job.target};
    in
    {
      initialize = true;
      repository = job.repository;
      user = job.user;
      passwordFile = targetCfg.passwordFile;
      rcloneConfigFile = targetCfg.rcloneConfigFile or null;

      paths = job.paths;
      exclude = job.exclude;
      extraBackupArgs = job.extraBackupArgs;
      timerConfig = job.timerConfig;
      pruneOpts = job.pruneOpts;

      backupPrepareCommand =
        if job.backupPrepareCommand != "" then ''
          #!${pkgs.runtimeShell}
          set -euo pipefail
          ${job.backupPrepareCommand}
        '' else null;

      backupCleanupCommand =
        if job.backupCleanupCommand != "" then ''
          #!${pkgs.runtimeShell}
          ${job.backupCleanupCommand}
        '' else null;
    };

  mkSystemdService = name: job:
    let
      targetCfg = targets.${job.target};
    in
    lib.nameValuePair "restic-backups-${name}" ({
      path = targetCfg.extraPath or [ ];
      after = job.after;
      requires = job.requires;
      serviceConfig =
        lib.optionalAttrs (job.user != "root") {
          SupplementaryGroups = [ "restic-backup" ];
        }
        // lib.optionalAttrs (job.workingDirectory != null) {
          WorkingDirectory = job.workingDirectory;
        };
    } // lib.optionalAttrs (job.conditionPathIsDirectory != null) {
      unitConfig.ConditionPathIsDirectory = job.conditionPathIsDirectory;
    });
in
{
  options.my.roles.backup = {
    enable = lib.mkEnableOption "Automated encrypted backups via restic";

    restic = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule resticJobSubmodule);
      default = { };
      description = "Named restic backup jobs.";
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

    users.groups.restic-backup = { };

    sops.secrets = lib.mkIf (usesTarget "gdrive") {
      "backup/restic-password" = {
        group = "restic-backup";
        mode = "0440";
      };
      "gdrive/client_id" = { };
      "gdrive/client_secret" = { };
      "backup/gdrive_token" = { };
    };

    sops.templates."backup-rclone.conf" = lib.mkIf (usesTarget "gdrive") {
      group = "restic-backup";
      mode = "0440";
      content = ''
        [gdrive]
        type = drive
        scope = drive.file
        client_id = ${config.sops.placeholder."gdrive/client_id"}
        client_secret = ${config.sops.placeholder."gdrive/client_secret"}
        token = ${config.sops.placeholder."backup/gdrive_token"}
        root_folder_id = ${fleet.backup.gdriveRootFolderId}
      '';
    };

    services.restic.backups = lib.mapAttrs mkResticBackup cfg.restic;
    systemd.services = lib.mapAttrs' mkSystemdService cfg.restic;
  };
}
