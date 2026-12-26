{ lib, pkgs, limineDir, limineConfig, rootSpec, rootDevice, snapshotSubvol
, secureBoot ? false, efiBinary ? "", limine ? null, sbctl ? null }:
pkgs.writeShellApplication {
  name = "limine-snapper-sync";
  runtimeInputs = [
    pkgs.python3
    pkgs.btrfs-progs
    pkgs.util-linux
  ] ++ lib.optionals secureBoot [ limine sbctl pkgs.sbsigntool ];
  text = ''
    exec python3 ${./limine-snapper-sync.py} \
      --limine-dir ${lib.escapeShellArg limineDir} \
      --limine-config ${lib.escapeShellArg limineConfig} \
      --root-spec ${lib.escapeShellArg rootSpec} \
      --root-device ${lib.escapeShellArg rootDevice} \
      --snapshot-subvol ${lib.escapeShellArg snapshotSubvol} \
      ${lib.optionalString secureBoot
        "--secure-boot --efi-binary ${lib.escapeShellArg efiBinary} --pristine-efi ${limine}/share/limine/BOOTX64.EFI"} \
      "$@"
  '';
}
