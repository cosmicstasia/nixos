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
