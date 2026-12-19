{ ... }:
{
  imports = [
    ./hardware-configuration.nix
  ];

  # Host-specific overrides go here.

  system.stateVersion = "26.11";
}
