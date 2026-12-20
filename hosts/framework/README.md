# Framework Laptop 13 Pro host

This host uses the `nixos-hardware` profile
`framework-intel-core-ultra-series3` (Intel Core Ultra Series 3 / Panther Lake).
If your machine is the AMD Ryzen AI 300 variant, change the profile in
`flake.nix` to `nixos-hardware.nixosModules.framework-amd-ai-300-series`.

## First deployment

1. Install NixOS on the laptop (or boot the installer).
2. Get this repo onto the machine (e.g. `git clone` your GitHub repo).
3. Generate the real hardware config and replace the placeholder:

   ```sh
   sudo nixos-generate-config --show-hardware-config > hosts/framework/hardware-configuration.nix
   ```

   (Keep any extra mount options you want; the placeholder at least boots a
   standard ext4 `/` + FAT `/boot` layout.)
4. Build and switch:

   ```sh
   sudo nixos-rebuild switch --flake ~/nixos#framework
   ```

   Since `system.stateVersion` is 26.11, a fresh install should be on NixOS
   26.11 or newer.

## Notes

- The NVIDIA module is only imported by `hosts/nixos`, not here.
- Steam uses the default Intel/AMD Mesa graphics on this host (no
  `nvidia-offload` env).
- Storage tuning (Btrfs subvolumes/scrub) stays in `hosts/nixos`; the generic
  workstation module still enables `fstrim` and `zramSwap`.
