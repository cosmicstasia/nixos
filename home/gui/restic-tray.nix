# Restic tray indicator: backup progress, "Back up now", mount snapshots for
# restoring files. The root-side actions go through restic-backup-ctl.
{ pkgs, ... }:
let
  tray = pkgs.callPackage ../../pkgs/restic-tray.nix { };
in
{
  home.packages = [ tray ];

  systemd.user.services.restic-tray = {
    Unit = {
      Description = "Restic backup tray indicator";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${tray}/bin/restic-tray";
      Restart = "on-failure";
      RestartSec = "3";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
