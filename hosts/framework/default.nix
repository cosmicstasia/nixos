# Framework Laptop 13 Pro (Intel Core Ultra Series 3).
# The hardware support profile (nixos-hardware
# `framework-intel-core-ultra-series3`: kernel params, fwupd, fingerprint,
# audio, udev rules, ...) is added in flake.nix.
{ ... }:
{
  imports = [
    ./hardware-configuration.nix
  ];

  # Host-specific overrides go here.

  system.stateVersion = "26.11";
}
