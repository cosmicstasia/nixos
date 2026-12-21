# Framework Laptop 13 Pro Host

This host uses the `nixos-hardware` profile `framework-intel-core-ultra-series3` (Intel Core Ultra Series 3 / Panther Lake). If your machine is the AMD Ryzen AI 300 variant, switch the profile in `flake.nix` to `nixos-hardware.nixosModules.framework-amd-ai-300-series`.

## First Deployment

1. Install NixOS on the laptop (or boot the installer).
2. Clone this repository to `~/nixos`.
3. Generate the real hardware config and replace the placeholder:

   ```sh
   sudo nixos-generate-config --show-hardware-config > hosts/framework/hardware-configuration.nix
   ```

4. Build and switch:

   ```sh
   nh os switch ~/nixos -- -H framework
   # or: sudo nixos-rebuild switch --flake ~/nixos#framework
   ```

   Since `system.stateVersion` is `26.11`, a fresh install should be on NixOS 26.11 or newer.

5. Optional post-install setup:
   - Run `herdr-sync-plugins` to install Herdr plugins on demand.
   - Run `gcalcli init` (or add this host's age key to `.sops.yaml` to reuse encrypted secrets).
   - Run `superwhisper settings` to configure Cloud or Offline dictation.

## Notes

- `modules/nixos/nvidia.nix` is only imported by `hosts/nixos`, not here.
- Steam uses the default Intel/AMD Mesa graphics on this host.
- Shared desktop features (Hyprland + Hyprspace, Quickshell bar/launcher/calendar/lock/greeter, Pods, Superwhisper, `run0` + Polkit fingerprint `sudo`, dynamic theme engine) are inherited automatically from `modules/nixos/workstation.nix` and `home/gui/`.
- Storage tuning (Btrfs subvolumes/scrub, Snapper, Restic) lives in `hosts/nixos`; add equivalent rules in `hosts/framework/default.nix` once disk layout is finalized.
