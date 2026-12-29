{ config, pkgs, lib, ... }:

let
  cfg = config.my.home.gaming;

  satisfactorySteamAppId = "526870";
  satisfactoryPrefix = "${config.xdg.dataHome}/Steam/steamapps/compatdata/${satisfactorySteamAppId}/pfx";
  satisfactoryScreenshotsDir = "${satisfactoryPrefix}/drive_c/users/steamuser/Documents/My Games/FactoryGame/Screenshots";
  satisfactoryScreenshotsGdriveFolderId = "1Imn7iu3m_89EKsvtsUpM5JonaKxIDMeJ";
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.home.rclone.enable;
        message = "my.home.gaming requires my.home.rclone.enable = true for Satisfactory screenshot uploads.";
      }
    ];

    systemd.user.services.satisfactory-screenshots-sync = {
      Unit = {
        Description = "Upload Satisfactory screenshots to Google Drive";
        After = [ "network-online.target" "sops-nix.service" ];
        ConditionPathIsDirectory = satisfactoryScreenshotsDir;
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${config.programs.rclone.package}/bin/rclone copy -v --ignore-existing \"${satisfactoryScreenshotsDir}\" gdrive,root_folder_id=${satisfactoryScreenshotsGdriveFolderId}:";
      };
    };

    systemd.user.timers.satisfactory-screenshots-sync = {
      Unit = {
        Description = "Periodically upload Satisfactory screenshots to Google Drive";
      };
      Timer = {
        OnCalendar = "daily";
        RandomizedDelaySec = "1h";
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };

    home.packages = [
      (pkgs.writeShellScriptBin "satisfactory-screenshots-sync" ''
        exec ${pkgs.systemd}/bin/systemctl --user start satisfactory-screenshots-sync.service
      '')

      (pkgs.writeShellScriptBin "satisfactory" ''
        ${lib.getExe pkgs.steam} steam://rungameid/${satisfactorySteamAppId}
      '')
    ];
  };
}
