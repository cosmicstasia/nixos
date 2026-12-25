# Root helper for the backup widget: start/stop a backup or mount/unmount
# snapshots. Permitted without an interactive prompt via a scoped polkit rule
# in hosts/nixos.
{ writeShellApplication, systemd }:
writeShellApplication {
  name = "restic-backup-ctl";
  runtimeInputs = [ systemd ];
  text = ''
    case "''${1:-}" in
      backup-now)
        systemctl start --no-block restic-backups-daily.service
        ;;
      stop-backup)
        systemctl stop restic-backups-daily.service
        ;;
      mount)
        systemctl start --no-block restic-mount.service
        ;;
      unmount)
        systemctl stop restic-mount.service
        ;;
      *)
        echo "usage: restic-backup-ctl {backup-now|stop-backup|mount|unmount}" >&2
        exit 2
        ;;
    esac
  '';
}
