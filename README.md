# NixOS flake

Multi-host NixOS configuration with Home Manager (`nixos-unstable`).

## Layout

```text
flake.nix                 # inputs, mkNixos helper, nixosConfigurations.*
users/anastasia.nix       # public identity (name, email, SSH/signing keys)
modules/nixos/
  common.nix              # host-agnostic baseline: nix settings, user, SSH,
                          # firewall, Tailscale, locale, stateVersion
  workstation.nix         # Hyprland + greetd desktop baseline and apps (Steam,
                          # 1Password, graphics, audio, Bluetooth, ...)
  nvidia.nix              # NVIDIA PRIME offload (imported by hosts/nixos only)
  limine-snapper-sync.nix # bootable Limine entries for Snapper root snapshots
home/
  cli/                    # shell, terminals, editors, CLI tools (shared all hosts)
  gui/                    # Hyprland + Quickshell, terminals, wallpapers,
                          # T3 Code service, 1Password/Zen integration, ...
  options.nix             # dotfiles.* options
hosts/
  nixos/                  # current desktop (Intel + NVIDIA, Btrfs)
  framework/              # Framework Laptop 13 Pro (Intel Core Ultra Series 3)
  _template/              # copy this to add another machine
pkgs/                     # local packages (workmux, hermes-desktop, ...)
wallpapers/               # theme wallpapers
themes/                   # theme palettes
```

## Rebuilding

```sh
update                       # alias for: sudo nixos-rebuild switch --flake ~/nixos#nixos
sudo nixos-rebuild switch --flake ~/nixos#<host>
```

Home Manager is integrated in the NixOS build, so one rebuild updates both.

## Adding a host

1. `cp -r hosts/_template hosts/<name>`
2. Generate its hardware config on the machine and replace
   `hosts/<name>/hardware-configuration.nix`:
   ```sh
   nixos-generate-config --show-hardware-config > hosts/<name>/hardware-configuration.nix
   ```
3. Add a line to `nixosConfigurations` in `flake.nix`:
   ```nix
   <name> = mkNixos { hostName = "<name>"; };
   ```
   Pass host-specific profiles through `extraModules` (see the `framework`
   host and `nixos-hardware`).
4. Keep host-specific hardware bits (GPU modules, filesystem mount options,
   Btrfs scrub) in the host folder, not in shared modules.

## Framework 13 Pro

See [`hosts/framework/README.md`](hosts/framework/README.md). In short: replace
the placeholder hardware config on the laptop, then
`sudo nixos-rebuild switch --flake ~/nixos#framework`.

## Desktop

Hyprland (Lua config in `home/gui/hyprland.nix`) with a Quickshell shell
(`home/gui/quickshell/main`: bar, launcher, notifications, OSD, polkit prompt,
power menu, cheat sheet) and greetd/tuigreet login. `SUPER+/` shows the
keybind cheat sheet; keybinds follow the previous tiling setup
(`SUPER+Return` terminal, `SUPER+Space` launcher, `SUPER+H/J/K/L` focus,
`SUPER+1…9` workspaces, `SUPER+Shift+H/J/K/L` swap windows, etc.).

## Themes

Runtime theming: one palette themes Hyprland, Quickshell, GTK/GTK4/libadwaita,
Qt (GTK3 platform theme), Ghostty, kitty, tmux, Neovim, btop, Starship, yazi,
bat, Emacs and the wallpaper.

```sh
theme                 # list themes (* marks active)
theme tokyo-night     # switch everything now (persisted)
```

Theme palettes live in `themes/<name>/` (`colors.toml`,
`btop.theme`, optional `light.mode`); the wallpaper comes from
`wallpapers/<name>/`. Add a theme by dropping its `colors.toml` (and
optional `btop.theme` / `light.mode`) there and rebuilding.

Runtime files are written under `~/.config/{hypr,quickshell,ghostty,kitty,nvim,tmux,btop,gtk-4.0,yazi,bat,emacs}/`
(plus `starship.toml`) and GTK gsettings; state is in
`~/.local/state/themes/current`. Hyprland, Quickshell, Ghostty, kitty, tmux and
a running Emacs server reload live; new Neovim/btop/yazi/bat instances pick up
the theme.

## Backups & snapshots

- **Snapper**: hourly timeline snapshots of `/` (stored in `/.snapshots`) and
  `/home` (`/home/.snapshots`, created automatically on first activation), plus
  a root snapshot on boot. Inspect with `sudo snapper -c root list` /
  `snapper -c home list`.
- **Bootable Limine snapshots**: `limine-snapper-sync` adds a Limine
  `/+Snapshots` submenu with the root snapshots that have a matching kept NixOS
  generation. Each entry boots a writable COW clone (`@limine-snapshot-boot/<id>`)
  with the matching generation's kernel/initrd, leaving the read-only Snapper
  snapshot untouched. Entries refresh after bootloader installs, on boot, when
  Snapper creates/cleans snapshots, and every 10 minutes; run
  `sudo limine-snapper-sync` manually to refresh immediately. Booting a snapshot
  is for recovery/inspection (e.g. copying back `/etc` or `/var` files); for a
  full system rollback use an older NixOS generation in Limine or
  `sudo nixos-rebuild switch --rollback`.
- **Restic**: daily at ~02:00 to
  `s3:https://s3.brookmimir.com/dell-xps-nixos-backups` (7 daily / 4 weekly /
  3 monthly, 10% read check). Secrets are encrypted with sops-nix in
  `secrets/nixos.yaml` (age identity from the host SSH ed25519 key).
  `scripts/migrate-restic-secrets.sh` migrates existing `/etc/restic` files into
  that encrypted file.
- **Restore**: mount snapshots from the Restic tray or run `restic mount` (or
  `restic restore <snapshot> --target /some/dir`) with
  `RESTIC_REPOSITORY`/`RESTIC_PASSWORD_FILE` pointing at the secrets.
- **Theme engine**: `theme <name>` updates Hyprland, Quickshell,
  GTK3/GTK4/libadwaita, Qt, Ghostty, kitty, tmux, Neovim, btop, Starship, yazi,
  bat, Emacs, icons and wallpaper.
