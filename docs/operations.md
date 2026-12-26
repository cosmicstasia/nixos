# Operations & Troubleshooting

## Deploying a host

Use a writable Git checkout with Nix, Git and the NixOS system tools available. On a minimal installer, `nix-shell -p git sops ssh-to-age openssh` provides the deployment tools. Use a NixOS release compatible with the configured state version (26.11 for the Framework). On an existing installation, review the state version and ensure the configured desktop user `anastasia` has login credentials before switching.

### Fresh installation

1. Boot in UEFI mode. Prepare the disks separately and mount the target root at `/mnt`, all additional filesystems below it, and a FAT EFI system partition at `/mnt/boot`. The installer validates local device paths, filesystem types and configured Btrfs subvolumes.
2. Use a checkout that will persist after reboot. The desktop aliases expect `/home/anastasia/nixos` on the installed system. For a new Framework with the default first-user UID, run these commands as the live image's regular user after mounting the target home filesystem.

   ```sh
   sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" /mnt/home/anastasia
   git clone https://github.com/cosmicstasia/nixos.git /mnt/home/anastasia/nixos
   cd /mnt/home/anastasia/nixos
   ./install.sh framework --install /mnt --dry-run
   SOPS_AGE_KEY_FILE=/path/to/recovery-age-key.txt ./install.sh framework --install /mnt
   ```

3. Follow the root and desktop password prompts. Check ownership of the checkout if your installer and desktop UIDs differ. Reboot when ready.

The `nixos` profile is specific to the Dell. It requires its recorded Btrfs layout and the original SSH host identity for SOPS. Restore the private key securely to `/mnt/etc/ssh/ssh_host_ed25519_key` before installing. The script checks that the key exists, not whether it decrypts the secrets. Keep private keys outside the checkout.

### SOPS recipients and the Attic cache

On an actual deployment (after confirmation, not `--dry-run`) the installer prepares SOPS access for the target host:

1. If `/etc/ssh/ssh_host_ed25519_key{.pub}` is missing on a fresh non-`nixos` install, it generates an ed25519 host key on the target.
2. It derives the host's age recipient with `ssh-to-age` and appends it under the `secrets/attic.yaml` rule in `.sops.yaml` if missing.
3. It runs `sops updatekeys --yes secrets/attic.yaml` so the new host can decrypt the Attic push token. This needs an existing age identity that can decrypt the file: the host's own key when deploying from an existing host (e.g. the Dell), or `SOPS_AGE_KEY_FILE`/`SOPS_AGE_KEY` for a fresh Framework install (use your backed-up recovery identity). If no decrypting key is available, the script leaves the recipient in `.sops.yaml`, restores `secrets/attic.yaml`, and exits with the next command to run on a machine that can decrypt.
4. The Framework host config includes `sops.secrets.attic_push_token`; the `attic-watch-store` service then pushes local builds on both hosts to `nix-cache` in the background.

Review and commit `.sops.yaml` and `secrets/attic.yaml` after the install (and after any failure that added a recipient). To finish a recipient update from the Dell manually:

```sh
tmp=$(mktemp)
sudo ssh-to-age -private-key -i /etc/ssh/ssh_host_ed25519_key > "$tmp"
chmod 600 "$tmp"
SOPS_AGE_KEY_FILE="$tmp" sops updatekeys --yes secrets/attic.yaml
rm -f "$tmp"
```

### Hardware and repeat deployments

Only files marked `# PLACEHOLDER` are generated automatically. The installer restores the placeholder after a preview, cancellation or preflight failure. Once confirmed, the generated file stays in the checkout even if activation fails. Review and commit it so subsequent deployments use the same hardware configuration. Existing machine-specific files are preserved. If a disk changes, regenerate and review the hardware file manually.

For another machine, copy `hosts/_template` to `hosts/<name>`, register the host in `flake.nix`, and `git add` its directory before running `./install.sh <name>`. Choose a matching hardware profile and state version first. Use `--yes` to skip only the deployment confirmation. Password prompts still apply.

## Rebuilding & Cleanup

```sh
update                                        # nh os switch ~/nixos
upgrade                                       # bump release tags + nix flake update + switch
nix flake check --no-build                    # fast eval check
sudo nixos-rebuild switch --rollback          # roll back immediately
gc                                            # sudo nh clean all --keep-since 14d --keep 5
sudo nh clean all --keep-since 14d --keep 5   # prune old generations & GC
```

`nh` evaluates as your user using your warm eval cache, shows a live build tree + package diff, and elevates via `run0` / Polkit only for the switch step.

## Snapshots (Snapper + Limine)

- **Root (`/`):** stored on `@snapshots` at `/.snapshots`, created hourly and on boot.
- **Home (`/home`):** stored at `/home/.snapshots` (nested Btrfs subvolume created automatically on activation).
- **Bootable Limine entries:** `limine-snapper-sync` populates `/+Snapshots` in Limine with writable COW clones (`@limine-snapshot-boot/<id>`) paired with the matching kernel/initrd.

```sh
journalctl -t limine-snapper-sync  # switch-time recovery warnings
sudo snapper -c root list
sudo snapper -c home list
sudo limine-snapper-sync            # manually refresh boot menu entries
```

When a menu entry expires, sync removes its clone only if the Btrfs UUID and generation still match the values recorded just after creation. Modified clones and older clones without a revision record remain under `@limine-snapshot-boot` and can consume space. Review them manually before deleting them.

For a full system rollback, prefer choosing an older NixOS generation in Limine or running `sudo nixos-rebuild switch --rollback`. Use `/+Snapshots` for inspecting or recovering individual files.

## Secure Boot

Limine is always signed with keys generated on the machine (`/var/lib/sbctl`), but the firmware enforces nothing until you add them:

1. `update`, then `sudo secure-boot status`. The keys, bootloader and boot menu lines should pass.
2. Put the firmware in setup mode. `sudo secure-boot enroll` prints the steps for the machine it runs on:
   - **Dell:** in the Secure Boot settings (Expert Key Management / Custom Mode), delete the Platform Key (PK), or all keys.
   - **Framework:** turn Enforce Secure Boot off, restore the factory Secure Boot settings, save and restart, then delete **only the Platform Key (PK)**. Do not use "Erase all Secure Boot Settings": on several Framework models it hides the firmware's settings from Linux and no keys can be added. Restoring the factory settings undoes that. Full steps: [Framework README](../hosts/framework/README.md#secure-boot).
3. Back in NixOS: `sudo secure-boot enroll`. Microsoft's and the vendor's keys stay trusted, because GPU and firmware-update code is signed with them. The CachyOS key for [anti-cheat games](#easy-anti-cheat-games) is added at the same time.
4. Reboot, turn Secure Boot on in the firmware if it is still off, and check `sudo secure-boot status` again.

The signed Limine only accepts the exact menu it was signed for, and each kernel and initrd must match its hash. The Snapper sync therefore re-signs Limine whenever the snapshot list changes, and writes the finished menu to `/boot/EFI/limine/limine.conf`; `/boot/limine/limine.conf` is only its input. Never edit either by hand.

- **Machine will not boot:** turn Secure Boot off and pick **NixOS recovery** in the firmware boot menu (or boot `\EFI\limine-recovery\BOOTX64.EFI`), then run `update`. It is an unsigned Limine without the menu check. The menu check applies even with Secure Boot off, so the normal entry can refuse a damaged menu either way.
- **Rolling back past the change that added this** (`switch --rollback` to an older generation): turn Secure Boot off first and delete `/boot/EFI/limine/limine.conf`, since the old installer does not sign Limine or know about that file. Picking an older generation in the boot menu is fine.
- **What it does not cover:** the disk is not encrypted. Someone with the laptop in hand can still read or change files on it, including the signing keys.

End-to-end VM test: `nix build --impure -L -f tests/secure-boot-vm.nix`.

## Easy Anti-Cheat Games

Games that use Easy Anti-Cheat Linux v2 (Fortnite so far) only start on a kernel signed by a vendor Epic trusts; one signed with this machine's own key does not count. `modules/nixos/eac.nix` adds a **NixOS EAC** boot entry on both hosts: the same system on CachyOS's signed kernel, with their signed NVIDIA modules on the Dell. Other games do not need it.

```sh
sudo secure-boot enroll   # once: adds CachyOS's key if it is not there yet
sudo eac status           # what is missing, if anything
sudo eac reboot           # restart into the entry once; the next restart is normal
```

The Limine menu has the same entry; choosing it restarts the machine once more on the way. Run `sudo eac status` again inside it to check everything the game looks at, then start the game from Heroic with a current Proton (GE-Proton or Proton-CachyOS). On the Dell, turn on the dedicated graphics card in the game's Heroic settings.

- `update` is refused inside the entry; restart into the normal one first. Hibernation and unsigned kernel modules do not work there either.
- `upgrade` also refreshes the signed files (`scripts/update-eac-pins.sh`, `pkgs/eac/sources.json`). Epic only offers its latest service, so if its download fails with a hash mismatch, run that script and update again.
- The key makes the firmware accept anything CachyOS signs with it. To turn all of this off, set `boot.eac.enable = false` and remove the "CachyOS EAC CA" certificate in the firmware.

End-to-end VM test: `nix build --impure -L -f tests/eac-vm.nix`.

## Backups (Restic + S3)

Nightly backups run at ~02:00 to `s3:https://s3.brookmimir.com/dell-xps-nixos-backups` (`hosts/nixos/default.nix`).

- Retention: `7 daily / 4 weekly / 3 monthly`, `10%` read check.
- `restic-wait-network` waits up to 60s for S3 reachability before pre-start so boot-time catch-up runs don't fail before Wi-Fi connects.
- Failed backups trigger a desktop notification via `restic-backup-notify.service`.
- Use the **Time Machine** bar widget to see the last run and live progress, start or stop a backup on demand, and restore files from snapshots into `~/Restored` (never in place). The same actions are available from the CLI via `restic-backup-ctl {backup-now|stop-backup|mount|unmount}` and snapshots at `/run/restic-mount/repository/snapshots`. A scoped Polkit rule allows the unit actions without a prompt. The snapshot mount runs read-only with `--allow-other` (`programs.fuse.userAllowOther`), exposes `fusermount` to restic, and grants the desktop user access to its parent directory via ACL. Original file permissions still apply, so restoring root-only files requires elevated privileges.

```sh
journalctl -u restic-backups-daily.service -n 80
sudo systemctl start restic-backups-daily.service
sudo systemctl reset-failed restic-backups-daily restic-backup-notify snapper-timeline
```

## Binary Cache (Attic)

- **Endpoint:** `https://attic.brookmimir.com/nix-cache` (public read, no token; configured in `modules/nixos/common.nix`).
- **Public key:** `nix-cache:DIECAygIp4vfjOgu2V+McoBEqn/Up6eZOAf4AsikIkg=`
- **DNS:** requires a Cloudflare `CNAME attic -> home.brookmimir.com` (DNS only / not proxied). Until that record exists, Nix falls back to `cache.nixos.org` after the 5 s connect timeout.
- **Push token:** stored encrypted in `secrets/attic.yaml` (same sops age key as the Restic secrets), written to `~/.config/attic/config.toml` on activation; the k8s Secret `attic-push-token` remains the source of truth if it needs re-encrypting.
- **Push:** `attic-watch-store.service` watches `/nix/store` and uploads new paths asynchronously (`attic watch-store -j 1`), so builds and `update` never wait on uploads. Manual pushes use `attic-push push attic:nix-cache <store-path>` (or `attic push ...`; the user's config comes from sops via `home/cli/attic.nix`).

- **Large pushes:** ingress-nginx needs `proxy-read-timeout`/`proxy-send-timeout` of 600s; the default 60s returns HTTP 504 partway through big paths.
- **Chunking:** 1 MiB average chunks (`nar-size-threshold = 1048576`, `min-size = 262144`, `avg-size = 1048576`, `max-size = 4194304`) to avoid RustFS small-write limits (60 writes/s).
- **Ops:** deployed in the `attic` namespace on the k8s cluster; SQLite index + signing key live on PVC `attic-data` (back this volume up separately from the S3 bucket `nix-attic`). The container image currently tracks `:latest`; pin it to a digest when convenient.

## Secrets (sops-nix)

Secrets are encrypted with the host SSH ed25519 key (age recipient listed in `.sops.yaml`).

| File | Secret Keys | Purpose |
| --- | --- | --- |
| `secrets/nixos.yaml` | `restic_password`, `restic_environment` | Restic password + `s3.brookmimir.com` S3 credentials |
| `secrets/gcalcli-oauth.bin` | binary file | `gcalcli` Google Calendar OAuth token (seeded writable at `~/.local/share/gcalcli/oauth`) |

Helper scripts:
- `./scripts/migrate-restic-secrets.sh` — encrypt `/etc/restic/{password,env}` into `secrets/nixos.yaml`.
- `./scripts/sync-gcal-secret.sh` — re-encrypt `~/.local/share/gcalcli/oauth` into `secrets/gcalcli-oauth.bin` after running `gcalcli init`.

## Herdr Plugins

Plugin installation is kept out of Home Manager activation so rebuilds stay fast (~1s). Sync or update plugins on demand:

```sh
herdr-sync-plugins
herdr plugin list
```

## Useful Diagnostics

```sh
# Boot timing
systemd-analyze
systemd-analyze blame | head -20

# Login & compositor logs (kept off tty1)
journalctl -t greeter -n 60
journalctl -t hyprland -n 60

# Desktop shell logs
journalctl --user -u quickshell.service -n 80
hyprctl configerrors
hyprctl plugin list

# Night light
night-light status --json

# AirPods & Dictation
pods status
superwhisper doctor
busctl --system introspect org.bluez /org/bluez/hci0 | grep AdvertisementMonitor

# Tailscale & DNS
tailscale status
tailscale dns status
```
