{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/nvidia.nix
  ];

  # Host-specific overrides go here.

  system.stateVersion = "26.11";
}
