# Framework Laptop 13 Pro Host

This host uses the `nixos-hardware` profile `framework-intel-core-ultra-series3` (Intel Core Ultra Series 3 / Panther Lake). If your machine is the AMD Ryzen AI 300 variant, switch the profile in `flake.nix` to `nixos-hardware.nixosModules.framework-amd-ai-300-series`.

## First Deployment

For a fresh installation, follow the [mounted-target instructions](../../docs/operations.md#fresh-installation). On an existing NixOS system, clone this repository to `~/nixos` and run the following from the checkout.

```sh
./install.sh framework --dry-run
./install.sh framework
```

The installer replaces the placeholder with the machine's generated hardware configuration after confirmation. Review and commit the generated file. Use NixOS 26.11 or newer for a fresh installation.

## Optional post-install setup

- Run `herdr-sync-plugins` to install Herdr plugins on demand.
- Run `gcalcli init` (or add this host's age key to `.sops.yaml` to reuse encrypted secrets).
- Run `superwhisper settings` to configure Cloud or Offline dictation.

## Notes

- `modules/nixos/nvidia.nix` is only imported by `hosts/nixos`, not here.
- Steam uses the default Intel/AMD Mesa graphics on this host.
- Shared desktop features (Hyprland + Hyprspace, Quickshell bar/launcher/calendar/lock/greeter, Pods, Superwhisper, `run0` + Polkit fingerprint `sudo`, dynamic theme engine) are inherited automatically from `modules/nixos/workstation.nix` and `home/gui/`.
- Storage tuning (Btrfs subvolumes/scrub, Snapper, Restic) lives in `hosts/nixos`; add equivalent rules in `hosts/framework/default.nix` once disk layout is finalized.
