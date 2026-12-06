{ config, lib, pkgs, fleet, ... }:

let
  cfg = config.my.roles.backup;
  pgDumpDir = "/var/backup/postgresql";
  hasPgDbs = cfg.postgresqlDatabases != [ ];
in
{
  options.my.roles.backup = {
    enable = lib.mkEnableOption "Automated encrypted backups to Google Drive via restic";

    repository = lib.mkOption {
      type = lib.types.str;
      default = "rclone:gdrive:${config.networking.hostName}";
      description = "Restic repository URL.";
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

    postgresqlDatabases = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "PostgreSQL databases to dump (custom format, uncompressed) before backing up.";
    };

    timerConfig = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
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

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !hasPgDbs || config.services.postgresql.enable;
        message = "my.roles.backup.postgresqlDatabases is non-empty, but services.postgresql.enable is false.";
      }
    ];

    sops.secrets."backup/restic-password" = { };
    sops.secrets."gdrive/client_id" = { };
    sops.secrets."gdrive/client_secret" = { };
    sops.secrets."backup/gdrive_token" = { };

    sops.templates."backup-rclone.conf" = {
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

    services.restic.backups.gdrive = {
      initialize = true;
      repository = cfg.repository;
      passwordFile = config.sops.secrets."backup/restic-password".path;
      rcloneConfigFile = config.sops.templates."backup-rclone.conf".path;

      paths = cfg.paths ++ lib.optionals hasPgDbs [ pgDumpDir ];
      exclude = cfg.exclude;
      timerConfig = cfg.timerConfig;
      pruneOpts = cfg.pruneOpts;

      backupPrepareCommand = lib.mkIf hasPgDbs ''
        #!${pkgs.runtimeShell}
        set -euo pipefail
        ${pkgs.coreutils}/bin/install -d -m 0700 ${pgDumpDir}
        ${pkgs.coreutils}/bin/rm -f ${pgDumpDir}/*.dump ${pgDumpDir}/*.dump.tmp
        ${lib.concatMapStringsSep "\n" (db: ''
          ${pkgs.util-linux}/bin/runuser -u postgres -- \
            ${config.services.postgresql.package}/bin/pg_dump \
            --format=custom \
            --compress=0 \
            ${lib.escapeShellArg db} \
            > ${pgDumpDir}/${lib.escapeShellArg db}.dump.tmp
          ${pkgs.coreutils}/bin/mv \
            ${pgDumpDir}/${lib.escapeShellArg db}.dump.tmp \
            ${pgDumpDir}/${lib.escapeShellArg db}.dump
        '') cfg.postgresqlDatabases}
      '';

      backupCleanupCommand = lib.mkIf hasPgDbs ''
        #!${pkgs.runtimeShell}
        ${pkgs.coreutils}/bin/rm -f ${pgDumpDir}/*.dump ${pgDumpDir}/*.dump.tmp
      '';
    };

    systemd.services.restic-backups-gdrive = {
      path = [ pkgs.rclone ];
      after = lib.optionals hasPgDbs [ "postgresql.service" ];
      requires = lib.optionals hasPgDbs [ "postgresql.service" ];
    };
  };
}
