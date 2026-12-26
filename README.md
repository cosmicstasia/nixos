<div align="center">

# NixOS Flake

**Multi-host NixOS + Home Manager configuration with a custom Hyprland & Quickshell desktop.**

![NixOS](https://img.shields.io/badge/NixOS-unstable-5277C3?logo=nixos&logoColor=white)
![Hyprland](https://img.shields.io/badge/Hyprland-Lua_config-58E1FF?logo=hyprland&logoColor=white)
![Quickshell](https://img.shields.io/badge/Quickshell-desktop_shell-7aa2f7)
![Secrets](https://img.shields.io/badge/Secrets-sops--nix-9ece6a)

[Architecture](docs/architecture.md) · [Desktop](docs/desktop.md) · [Theming](docs/theming.md) · [Operations](docs/operations.md) · [Framework Setup](hosts/framework/README.md)

</div>

---

## Highlights

- **Declarative multi-host flake** sharing one baseline across the current Dell XPS (`nixos`) and upcoming Framework Laptop 13 Pro (`framework`), with a copy-ready `hosts/_template`.
- **Silent, fast boot chain (~13.8s):** Limine bootloader (Tokyo Night themed) → Plymouth `hexagon` splash → custom **Quickshell greetd** login screen under Cage → **Hyprland** (Lua config).
- **Custom Quickshell desktop shell** (`home/gui/quickshell/main`):
  - **Top bar** with NixOS menu, workspaces, clock, media player with album art & seek popup, collapsible/pinnable system tray, volume/audio mixer, rich Wi-Fi menu, Bluetooth, **AirPods (Superwhisper Pods)**, **Tailscale**, battery, notifications, and power menu — **hold `SUPER` + drag** to rearrange widgets across left / centre / right.
  - **Raycast-style launcher** (`SUPER+Space`) with instant file + content search (safe-Rust `fileindex` daemon), frecency ranking, calculator, unit conversions, clipboard history, emoji picker, theme switcher with live wallpaper/window previews, and `Ctrl+K` action panel.
  - **Two-pane Calendar** with **Google Calendar** sync (`gcalcli`), event dots, join links, and quick-add.
  - **Hyprspace** translucent workspace overview (`SUPER+G` or 4-finger swipe up).
  - **Custom lock screen & Polkit dialog** with animated fingerprint authentication and password fallback (`sudo` routes through `run0` + Polkit!).
  - **Superwhisper** dictation toggled with `Alt+Space`.
- **19 dynamic themes** (`theme <name>`) with perceptual contrast ramps, live cross-fades, per-theme wallpaper cycling, and full sync across Hyprland, Quickshell, lock screen, greeter, GTK3/GTK4/libadwaita, Qt, Ghostty, kitty, tmux, herdr, OpenCode, Neovim, Helix, Zed, VS Code, Strata, btop, Starship, yazi, bat, and Emacs.
- **Resilient backups & secrets:** hourly Snapper snapshots + bootable Limine COW recovery entries, nightly Restic S3 backups (`s3.brookmimir.com`) with a Quickshell Time Machine widget (status, on-demand runs, snapshot restore browser), and **sops-nix** encrypted secrets (Restic/S3 creds + `gcalcli` OAuth token).
- **Fast rebuilds** using `nh os switch`, `@wheel` trusted users, disabled HTML doc builds, and on-demand `herdr-sync-plugins`.

---

## Install or deploy

Clone the repository into `~/nixos` on the target NixOS machine. Run the installer as your normal user from the checkout. It requests elevated access when needed.

```sh
./install.sh --list                  # show hosts exported by the locked flake
./install.sh framework --dry-run     # check mounts and preview the build
./install.sh framework               # confirm and switch now
./install.sh                         # use the current short hostname
./install.sh --boot                  # activate on next boot
```

For a **fresh install**, boot the NixOS installer, mount the target filesystems and EFI partition, then run `./install.sh framework --install /mnt`. See the [deployment guide](docs/operations.md#deploying-a-host) for disk layout, account and secret requirements. The script never partitions or formats disks.

## Quick Start

```sh
# Daily rebuild & switch (alias for `nh os switch ~/nixos`)
update

# Bump release-pinned inputs (Hermes Agent, Strata), update all flake inputs,
# and switch
upgrade

# Only bump release-pinned flake inputs (Hermes Agent, Strata) and lock them
./scripts/update-tag-pins.sh

# Explicit host switch
nh os switch ~/nixos -- -H <host>

# Preview changes without switching
nix flake check --no-build

# Roll back to previous generation
sudo nixos-rebuild switch --rollback

# Clean old generations (matches configured nh retention: 14d / keep 5)
sudo nh clean all --keep-since 14d --keep 5
```

Home Manager is integrated into the NixOS configuration (`useGlobalPkgs = true`), so one rebuild updates both system and user environments.

---

## Repository Layout

```text
.
├── flake.nix                  # Flake inputs, mkNixos helper, nixosConfigurations.*
├── flake.lock                 # Pinned revisions
├── .sops.yaml                 # sops age recipient rules (*.yaml, *.bin)
├── users/
│   └── anastasia.nix          # Public identity & SSH/signing keys
├── hosts/
│   ├── nixos/                 # Dell XPS (Intel + NVIDIA PRIME, Btrfs, Snapper, Restic)
│   ├── framework/             # Framework Laptop 13 Pro (nixos-hardware profile)
│   └── _template/             # Starter directory for adding a new host
├── modules/nixos/
│   ├── common.nix             # Nix tuning, DNS (Cloudflare), SSH, Tailscale, docs off
│   ├── workstation.nix        # Boot/Plymouth, greetd, Hyprland, PipeWire, run0/polkit, fprintd
│   ├── greeter/shell.qml      # Minimal Quickshell greetd login screen
│   ├── nvidia.nix             # NVIDIA PRIME offload (imported by hosts/nixos)
│   └── limine-snapper-sync.nix# Bootable Limine entries for Snapper root snapshots
├── home/
│   ├── options.nix            # Shared dotfiles.* options
│   ├── cli/                   # Headless tools: zsh, nushell, git, ssh, tmux, nvim, helix, yazi, herdr, agents
│   └── gui/                   # Hyprland Lua, Quickshell (main + lock), theme engine, GUI apps
├── pkgs/                      # Local packages (artcraft-launcher, fileindex, lock-screen, restic-time-machine, ...)
├── secrets/                   # sops-encrypted secrets (nixos.yaml, gcalcli-oauth.bin)
├── scripts/                   # Secret migration, sync & release-pin helpers
├── themes/                    # 19 theme palettes (colors.toml, btop.theme, neovim.lua)
├── wallpapers/                # Theme wallpaper packs
└── docs/                      # Detailed documentation
```

---

## Hosts

| Host | Hardware | GPU | Storage / Backups | Notes |
| --- | --- | --- | --- | --- |
| `nixos` | Dell XPS | Intel + NVIDIA (`PRIME` offload) | Btrfs + Snapper + Limine snapshots + Restic S3 | Primary workstation |
| `framework` | Framework Laptop 13 Pro | Intel Core Ultra Series 3 | Replace placeholder `hardware-configuration.nix` | See [`hosts/framework/README.md`](hosts/framework/README.md) |

---

## Essential Keybinds

Press **`SUPER+/`** anywhere for the live cheat sheet.

| Keys | Action |
| --- | --- |
| `SUPER+Return` / `SUPER+Shift+Return` | Ghostty terminal / Zen Browser |
| `SUPER+Shift+X` | X web app in a frameless Chromium app window |
| `SUPER+Space` | Raycast-style launcher |
| `Alt+Space` | Toggle Superwhisper dictation |
| `SUPER+G` / `4-finger ↑` | Hyprspace workspace overview |
| `SUPER+Ctrl+T` | Theme picker (live preview + wallpaper cycle) |
| `SUPER+Shift+V` | Clipboard history |
| `SUPER+Shift+T` | btop in a floating window |
| `SUPER+C` / `SUPER+N` | Quick settings / Notification centre |
| `SUPER+Shift+N` / `SUPER+Alt+N` / `SUPER+Ctrl+N` | Notifications: Do Not Disturb / replay history / keyboard control |
| `SUPER+Esc` / `SUPER+Shift+Esc` | Lock screen / Power menu |
| `SUPER+1…9` / `SUPER+Shift+1…9` | Switch workspace / send window |
| `SUPER+H/J/K/L` | Focus window (`+Shift` swaps) |
| `SUPER+drag` on top bar | Move bar widgets across left / centre / right |
| `SUPER+Shift+S` / `Print` / `SUPER+Print` / `Shift+Print` | Screenshot overlay (smart select / region / quick full screen) |
| `SUPER+Shift+R` | Toggle screen recording (capture menu adds Screen + Mic / Screen + Webcam) |

---

## Documentation

| Guide | What's inside |
| --- | --- |
| [`docs/architecture.md`](docs/architecture.md) | Flake design, module layering, boot & session chain, adding hosts |
| [`docs/desktop.md`](docs/desktop.md) | Bar, launcher, media/audio/Wi-Fi/Pods/Tailscale/Calendar popups, lock screen, gestures |
| [`docs/theming.md`](docs/theming.md) | Theme engine CLI, wallpaper cycling, contrast ramps, adding custom themes |
| [`docs/operations.md`](docs/operations.md) | Rebuilds, rollbacks, Snapper/Limine recovery, Restic + sops secrets, troubleshooting |
| [`hosts/framework/README.md`](hosts/framework/README.md) | First-time deployment checklist for the Framework Laptop 13 Pro |

---

## Credits

- **[Omarchy](https://omarchy.org)** inspired these dotfiles, along with some of the Quickshell components, architecture and features used here.
