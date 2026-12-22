# Operations & Troubleshooting

## Rebuilding & Cleanup

```sh
update                                        # nh os switch ~/nixos
nix flake check --no-build                    # fast eval check
sudo nixos-rebuild switch --rollback          # roll back immediately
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

## Backups (Restic + S3)

Nightly backups run at ~02:00 to `s3:https://s3.brookmimir.com/dell-xps-nixos-backups` (`hosts/nixos/default.nix`).

- Retention: `7 daily / 4 weekly / 3 monthly`, `10%` read check.
- `restic-wait-network` waits up to 60s for S3 reachability before pre-start so boot-time catch-up runs don't fail before Wi-Fi connects.
- Failed backups trigger a desktop notification via `restic-backup-notify.service`.
- Use the **Restic tray icon** (or `restic-backup-ctl {backup-now|mount|unmount}`) to run backups on demand or browse snapshots at `/run/restic-mount/repository/snapshots`. A scoped Polkit rule allows both actions without a prompt. The parent directory requires membership in `restic-restore`. Start a fresh login session after the first switch to pick up this group. Original file permissions apply, so restoring root-only files requires elevated privileges.

```sh
journalctl -u restic-backups-daily.service -n 80
sudo systemctl start restic-backups-daily.service
sudo systemctl reset-failed restic-backups-daily restic-backup-notify snapper-timeline
```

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

# AirPods & Dictation
pods status
superwhisper doctor
busctl --system introspect org.bluez /org/bluez/hci0 | grep AdvertisementMonitor

# Tailscale & DNS
tailscale status
tailscale dns status
```
