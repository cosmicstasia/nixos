# Framework Laptop 13 Pro (Intel Core Ultra Series 3).
# The hardware support profile (nixos-hardware
# `framework-intel-core-ultra-series3`: kernel params, fwupd, fingerprint,
# audio, udev rules, ...) is added in flake.nix.
{ user, ... }:
{
  imports = [
    ./hardware-configuration.nix
  ];

  # Attic push token. secrets/attic.yaml must include this host's SSH-derived
  # age recipient; install.sh adds it on deployment. The attic-watch-store
  # service then pushes local builds to the cache in the background.
  sops = {
    defaultSopsFile = ../../secrets/attic.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    secrets.attic_push_token = {
      owner = user.name;
      mode = "0400";
    };
  };

  # Host-specific overrides go here.

  system.stateVersion = "26.11";
}
