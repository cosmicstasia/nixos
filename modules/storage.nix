{ ... }:

{
  fileSystems = {
    "/".options = [ "compress=zstd:3" "noatime" ];
    "/home".options = [ "compress=zstd:3" "noatime" ];
    "/nix".options = [ "compress=zstd:3" "noatime" ];
    "/var/log".options = [ "compress=zstd:3" "noatime" ];
    "/.snapshots".options = [ "compress=zstd:3" "noatime" ];
  };

  services.btrfs.autoScrub.enable = true;
  services.fstrim.enable = true;
}
