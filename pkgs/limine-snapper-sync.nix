{ lib, pkgs, limineDir, limineConfig, rootSpec, rootDevice, snapshotSubvol }:
pkgs.writeShellApplication {
  name = "limine-snapper-sync";
  runtimeInputs = [
    pkgs.python3
    pkgs.btrfs-progs
    pkgs.util-linux
  ];
  text = ''
    exec python3 ${./limine-snapper-sync.py} \
      --limine-dir ${lib.escapeShellArg limineDir} \
      --limine-config ${lib.escapeShellArg limineConfig} \
      --root-spec ${lib.escapeShellArg rootSpec} \
      --root-device ${lib.escapeShellArg rootDevice} \
      --snapshot-subvol ${lib.escapeShellArg snapshotSubvol} \
      "$@"
  '';
}
