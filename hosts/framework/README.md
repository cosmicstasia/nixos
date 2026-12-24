# Framework Laptop 13 Pro Host

This host uses the `nixos-hardware` profile `framework-intel-core-ultra-series3` (Intel Core Ultra Series 3 / Panther Lake). If your machine is the AMD Ryzen AI 300 variant, switch the profile in `flake.nix` to `nixos-hardware.nixosModules.framework-amd-ai-300-series`.

## First Deployment

For a fresh installation, follow the [mounted-target instructions](../../docs/operations.md#fresh-installation). On an existing NixOS system, clone this repository to `~/nixos` and run the following from the checkout.

```sh
./install.sh framework --dry-run
SOPS_AGE_KEY_FILE=/path/to/recovery-age-key.txt ./install.sh framework
```

The installer replaces the placeholder with the machine's generated hardware configuration after confirmation. It also adds this host's SSH-derived age recipient to `.sops.yaml`, updates `secrets/attic.yaml` so the Framework can read the Attic push token, and generates `/etc/ssh/ssh_host_ed25519_key` if a fresh install has none. Review and commit `hosts/framework/hardware-configuration.nix`, `.sops.yaml` and `secrets/attic.yaml`. Use NixOS 26.11 or newer for a fresh installation.

`SOPS_AGE_KEY_FILE` is needed on a fresh install because the target cannot decrypt the existing `secrets/attic.yaml` yet; provide your backed-up recovery age key (or run `sops updatekeys --yes secrets/attic.yaml` on the Dell after the installer adds the recipient, then re-run). On an existing host, the installer can use the host's own key.

## Optional post-install setup

- Run `herdr-sync-plugins` to install Herdr plugins on demand.
- Run `gcalcli init` if you want Google Calendar on this host (its OAuth secret is Dell-only unless this host's recipient is added to `.sops.yaml` and the secret is re-encrypted).
- Run `superwhisper settings` to configure Cloud or Offline dictation.

## Notes

- `modules/nixos/nvidia.nix` is only imported by `hosts/nixos`, not here.
- Steam uses the default Intel/AMD Mesa graphics on this host.
- Shared desktop features (Hyprland + Hyprspace, Quickshell bar/launcher/calendar/lock/greeter, Pods, Superwhisper, `run0` + Polkit fingerprint `sudo`, dynamic theme engine) are inherited automatically from `modules/nixos/workstation.nix` and `home/gui/`.
- Storage tuning (Btrfs subvolumes/scrub, Snapper, Restic) lives in `hosts/nixos`; add equivalent rules in `hosts/framework/default.nix` once disk layout is finalized.
