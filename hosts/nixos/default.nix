{ lib, pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/nvidia.nix
  ];

  # Host-specific overrides go here.

  # Btrfs storage layout (subvolumes are defined in hardware-configuration.nix).
  fileSystems = {
    "/".options = [ "compress=zstd:3" "noatime" ];
    "/home".options = [ "compress=zstd:3" "noatime" ];
    "/nix".options = [ "compress=zstd:3" "noatime" ];
    "/var/log".options = [ "compress=zstd:3" "noatime" ];
    "/.snapshots".options = [ "compress=zstd:3" "noatime" ];
  };
  services.btrfs.autoScrub.enable = true;

  # Automatic Btrfs snapshots of / (stored on the @snapshots subvolume at
  # /.snapshots): hourly timeline snapshots plus one on each boot.
  services.snapper = {
    snapshotRootOnBoot = true;
    snapshotInterval = "hourly";
    cleanupInterval = "1d";
    persistentTimer = true;
    configs.root = {
      SUBVOLUME = "/";
      FSTYPE = "btrfs";
      ALLOW_USERS = [ "anastasia" ];
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = 10;
      TIMELINE_LIMIT_DAILY = 7;
      TIMELINE_LIMIT_WEEKLY = 4;
      TIMELINE_LIMIT_MONTHLY = 0;
      TIMELINE_LIMIT_YEARLY = 0;
      NUMBER_CLEANUP = true;
      NUMBER_LIMIT = 10;
    };
  };

  # Restic backups to S3 (s3.brookmimir.com). Credentials live in the
  # root-only /etc/restic/env and /etc/restic/password files, not in Nix.
  services.restic.backups.daily = {
    initialize = true;
    repository = "s3:https://s3.brookmimir.com/dell-xps-nixos-backups";
    passwordFile = "/etc/restic/password";
    environmentFile = "/etc/restic/env";
    paths = [
      "/home/anastasia"
      "/etc"
    ];
    exclude = [
      "/home/anastasia/.cache"
      "/home/anastasia/.local/share/Trash"
      "/home/anastasia/.local/share/nvim/lazy"
      "/home/anastasia/.local/share/Steam"
      "/home/anastasia/.local/share/flatpak"
      "/home/anastasia/.local/share/containers"
      "/home/anastasia/.cargo/registry"
      "/home/anastasia/.rustup"
      "/home/anastasia/.bun/install/cache"
      "/home/anastasia/.npm"
      "/home/anastasia/.local/share/pnpm/store"
      "node_modules"
    ];
    timerConfig = {
      OnCalendar = "*-*-* 02:00:00";
      Persistent = true;
      RandomizedDelaySec = "15m";
    };
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 3"
    ];
    checkOpts = [ "--read-data-subset=10%" ];
    inhibitsSleep = true;
  };

  # Run Steam on the NVIDIA dGPU by default (same env as `nvidia-offload`).
  programs.steam.package = pkgs.steam.override {
    extraEnv = {
      __NV_PRIME_RENDER_OFFLOAD = "1";
      __NV_PRIME_RENDER_OFFLOAD_PROVIDER = "NVIDIA-G0";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      __VK_LAYER_NV_optimus = "NVIDIA_only";
    };
  };

  system.stateVersion = "26.11";
}
