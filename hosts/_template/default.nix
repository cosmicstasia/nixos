# Template for a new NixOS host. To add a machine:
#   1. cp -r hosts/_template hosts/<name>
#   2. Put its generated hardware-configuration.nix in hosts/<name>/
#   3. Add `name = mkNixos { hostName = "name"; };` in flake.nix
#      (plus extraModules such as nixos-hardware profiles if needed).
{ ... }:
{
  imports = [
    ./hardware-configuration.nix
  ];

  # Host-specific overrides go here (GPU, filesystems, etc.).

  system.stateVersion = "26.11";
}
