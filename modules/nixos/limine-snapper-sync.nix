# Bootable Limine entries for Snapper root snapshots.
#
# Limine already lists NixOS generations; this adds a collapsed /+Snapshots
# group generated from /.snapshots. Each entry boots a writable
# copy-on-write clone of the snapshot in the top-level subvolume
# @limine-snapshot-boot (so the original read-only Snapper snapshot is never
# modified), using the kernel/initrd of the NixOS generation whose /etc/static
# matches that snapshot.
{ config, lib, pkgs, ... }:
let
  cfg = config.services.limine-snapper-sync;
  rootFs = config.fileSystems."/";
  snapFs = config.fileSystems."/.snapshots";
  subvolOf =
    fs:
    let
      opts = fs.options or [ ];
      matches = lib.filter (o: lib.hasPrefix "subvol=" o) opts;
    in
    if matches == [ ] then null else lib.removePrefix "subvol=" (builtins.head matches);
  rootDevice = rootFs.device or "";
  rootSpec =
    if lib.hasPrefix "/dev/disk/by-uuid/" rootDevice then
      "UUID=" + lib.removePrefix "/dev/disk/by-uuid/" rootDevice
    else if lib.hasPrefix "/dev/disk/by-partuuid/" rootDevice then
      "PARTUUID=" + lib.removePrefix "/dev/disk/by-partuuid/" rootDevice
    else if lib.hasPrefix "/dev/disk/by-label/" rootDevice then
      "LABEL=" + lib.removePrefix "/dev/disk/by-label/" rootDevice
    else
      rootDevice;
  snapshotSubvol = subvolOf snapFs;
  limineMountPoint = config.boot.loader.efi.efiSysMountPoint;
  limineDir = "${limineMountPoint}/limine";
  limineConfig = "${limineDir}/limine.conf";
  secureBoot = config.boot.loader.limine.secureBoot;
  # Status 3 means Limine would refuse its menu, so the install must fail loudly.
  syncOnInstall = ''
    status=0
    ${script}/bin/limine-snapper-sync --installed || status=$?
    if [ "$status" = 3 ]; then
      echo "error: the signed boot menu is broken. Do not reboot; fix the error above and run update again." >&2
      exit 1
    elif [ "$status" != 0 ]; then
      echo "warning: Limine snapshot sync failed. Recovery entries may be stale." >&2
    fi
  '';
  syncOnSwitch = ''
    if ! ${script}/bin/limine-snapper-sync; then
      warning="Limine snapshot sync failed. Recovery entries may be stale. Run limine-snapper-sync as root to retry."
      echo "warning: $warning" >&2
      ${pkgs.util-linux}/bin/logger -p daemon.warning -t limine-snapper-sync -- "$warning" || echo "Could not log warning to journal" >&2
    fi
  '';
  script = pkgs.callPackage ../../pkgs/limine-snapper-sync.nix {
    inherit
      limineDir
      limineConfig
      rootSpec
      rootDevice
      snapshotSubvol
      ;
    secureBoot = secureBoot.enable;
    inherit (secureBoot) sbctl;
    limine = config.boot.loader.limine.package;
    efiBinary = "${limineMountPoint}/efi/limine/BOOTX64.EFI";
  };
in
{
  options.services.limine-snapper-sync = {
    enable = lib.mkEnableOption "bootable Limine entries for Snapper root snapshots";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = config.boot.loader.limine.enable;
            message = "services.limine-snapper-sync requires boot.loader.limine.enable.";
          }
          {
            assertion = (rootFs.fsType or "") == "btrfs";
            message = "services.limine-snapper-sync requires a btrfs root filesystem.";
          }
          {
            assertion = config.fileSystems ? "/.snapshots" && snapshotSubvol != null;
            message = "services.limine-snapper-sync requires /.snapshots on its own btrfs subvolume.";
          }
          {
            assertion = rootSpec != "";
            message = "services.limine-snapper-sync could not determine the root device.";
          }
        ];

        # Markers in limine.conf where the sync script writes the snapshot menu.
        boot.loader.limine.extraEntries = ''
          # >>> limine-snapper-sync
          # <<< limine-snapper-sync
        '';

        # Refresh the snapshot menu right after Limine rewrites limine.conf.
        boot.loader.limine.extraInstallCommands = lib.mkAfter syncOnInstall;
        system.activationScripts.limineSnapperSync = lib.mkAfter syncOnSwitch;

        environment.systemPackages = [ script ];

        systemd.services.limine-snapper-sync = {
          description = "Sync Snapper root snapshots into the Limine boot menu";
          wantedBy = [ "multi-user.target" ];
          after = [ "local-fs.target" ];
          requires = [ "local-fs.target" ];
          unitConfig.ConditionPathExists = limineConfig;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${script}/bin/limine-snapper-sync";
          };
        };

        systemd.timers.limine-snapper-sync = {
          description = "Periodically refresh Limine snapshot entries";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            Unit = "limine-snapper-sync.service";
            OnBootSec = "2min";
            OnUnitActiveSec = "10min";
          };
        };
      }
      (lib.mkIf (config.services.snapper.configs != { }) {
        systemd.services.snapper-timeline.onSuccess = [ "limine-snapper-sync.service" ];
        systemd.services.snapper-cleanup.onSuccess = [ "limine-snapper-sync.service" ];
      })
      (lib.mkIf config.services.snapper.snapshotRootOnBoot {
        systemd.services.snapper-boot.onSuccess = [ "limine-snapper-sync.service" ];
      })
    ]
  );
}
