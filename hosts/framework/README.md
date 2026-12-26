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

## Secure Boot

Do this after the first successful boot into the installed system. Until then, leave Secure Boot off in the firmware.

> **Do not use "Erase all Secure Boot Settings".** On several Framework models it hides the firmware's settings from Linux, and no keys can be added. If it has already happened, start at step 2: restoring the factory settings undoes it.

1. Check that the bootloader is signed. The keys, bootloader and boot menu lines should pass; if they do not, run `update` first.

   ```sh
   sudo secure-boot status
   ```

2. Open the firmware with `systemctl reboot --firmware-setup`, or press F2 while the laptop starts. Under **Administer Secure Boot**:
   - turn **Enforce Secure Boot** off;
   - choose **Restore Secure Boot to Factory Settings**;
   - save, restart and open the same menu again.
3. Under **PK Options**, delete the **Platform Key (PK)** and nothing else. Leave KEK, DB and DBX alone. Save and boot into NixOS.
4. Add the keys. This adds this laptop's own keys and CachyOS's key for anti-cheat games, and keeps Microsoft's and Framework's trusted.

   ```sh
   sudo secure-boot enroll
   ```

5. Go back to **Administer Secure Boot**, turn **Enforce Secure Boot** on, and boot into NixOS.
6. Confirm that it says `Secure Boot: on`:

   ```sh
   sudo secure-boot status
   ```

`update` signs everything from then on. Menu names can differ slightly between firmware versions. These steps come from reports by owners of other Framework 13 models and have not been tried on the 13 Pro yet.

If the laptop does not boot, turn **Enforce Secure Boot** off and choose **NixOS recovery** in the boot menu (F12), then run `update`. See [Secure Boot](../../docs/operations.md#secure-boot) for how the signing works, and [Easy Anti-Cheat Games](../../docs/operations.md#easy-anti-cheat-games) for the separate gaming boot entry.

## Optional post-install setup

- Run `herdr-sync-plugins` to install Herdr plugins on demand.
- Run `gcalcli init` if you want Google Calendar on this host (its OAuth secret is Dell-only unless this host's recipient is added to `.sops.yaml` and the secret is re-encrypted).
- Run `superwhisper settings` to configure Cloud or Offline dictation.

## Notes

- `modules/nixos/nvidia.nix` is only imported by `hosts/nixos`, not here.
- Steam uses the default Intel/AMD Mesa graphics on this host.
- Shared desktop features (Hyprland + Hyprspace, Quickshell bar/launcher/calendar/lock/greeter, Pods, Superwhisper, `run0` + Polkit fingerprint `sudo`, dynamic theme engine) are inherited automatically from `modules/nixos/workstation.nix` and `home/gui/`.
- Storage tuning (Btrfs subvolumes/scrub, Snapper, Restic) lives in `hosts/nixos`; add equivalent rules in `hosts/framework/default.nix` once disk layout is finalized.
