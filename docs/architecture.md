# Architecture

This flake is organized around clear boundaries so shared configuration stays reusable across machines while hardware, storage, and secrets remain host-scoped.

## Flake Inputs

| Input | Purpose |
| --- | --- |
| `nixpkgs` | `nixos-unstable` package set and NixOS modules |
| `home-manager` | Declarative user environment integrated via `useGlobalPkgs` |
| `zen-browser` | Zen Browser desktop package |
| `nixos-hardware` | Hardware profiles (used by `framework`) |
| `sops-nix` | Encrypted secrets decrypted at activation/boot using host SSH ed25519 keys |
| `superwhisper` | Official Superwhisper Linux package + Home Manager module |
| `pods` | Superwhisper Pods Rust AirPods daemon + CLI + Home Manager module |

All inputs follow `nixpkgs` (and `home-manager` where applicable) to avoid duplicate evaluations and redundant downloads.

## Layering

1. **Identity (`users/anastasia.nix`)** — public user metadata (name, full name, email, SSH authorized keys, signing keys).
2. **System baseline (`modules/nixos/common.nix`)** — Nix daemon tuning, `@wheel` trusted users, Cloudflare DNS via NetworkManager `[global-dns]`, Tailscale mesh + operator flag, OpenSSH (key-only), firewall, disabled HTML/doc/info manual builds, `stateVersion`.
3. **Workstation baseline (`modules/nixos/workstation.nix`)** — Limine bootloader, silent Plymouth `hexagon` splash, Cage + Quickshell greetd login screen, Hyprland, PipeWire, Bluetooth (`Experimental = true` for Pods adverts), `fprintd`, `run0` + `run0-sudo-shim` (Polkit-backed `sudo`), `nh`, `zramSwap`, `fstrim`, desktop services.
4. **Optional hardware/feature modules** — imported only by hosts that need them:
   - `modules/nixos/nvidia.nix` — hybrid Intel + NVIDIA PRIME offload (`hosts/nixos`).
   - `modules/nixos/limine-snapper-sync.nix` — bootable Limine COW snapshot entries (`hosts/nixos`).
5. **Host definitions (`hosts/<name>/`)** — filesystems, Btrfs options, Snapper schedules, Restic backups, sops secret bindings, host-specific polkit rules.
6. **Home Manager (`home/`)** — split into:
   - `home/cli/` — headless terminal, shell, editors, git, ssh, tmux, yazi, herdr, coding agent configs & skills.
   - `home/gui/` — Hyprland (Lua), Quickshell (`main` and `lock`), Ghostty, kitty, Emacs, dynamic theme engine, wallpapers, GUI apps.

## Boot & Login Chain

```text
UEFI → Limine (2s timeout, Tokyo Night theme, /+Snapshots submenu)
     → Linux latest kernel (consoleLogLevel=0, quiet, rd.udev.log_level=3)
     → Plymouth hexagon animation (--retain-splash into greeter)
     → greetd (Type=simple, stdout/stderr → journal)
     → Cage → Quickshell greeter (modules/nixos/greeter/shell.qml)
     → hyprland-session wrapper (clears tty1, routes logs → journalctl -t hyprland)
     → Hyprland (Lua config + Hyprspace plugin)
     → hyprland-session.target
          ├── quickshell.service (PartOf, KillMode=process)
          ├── fileindex.service (home file + content indexer)
          ├── theme-restore.service (KillMode=process for swaybg)
          ├── hypridle.service
          ├── wlsunset.service (auto) / wlsunset-warm.service (manual override)
          ├── cliphist.service / cliphist-images.service
          ├── podsd.service (PODS_TRAY=0)
          └── superwhisper.service
```

### Apps started from the shell

`AppLaunch.qml` starts every app (launcher, dock, menus, notification clicks) in its own `systemd-run --scope`, and opens `Terminal=true` entries in Ghostty. App memory and out-of-memory kills therefore stay out of `quickshell.service`.

### Why `KillMode = "process"` and `PartOf` matter

- `KillMode = "process"` ensures restarting `quickshell.service` (or `theme-restore.service`) never kills apps launched from the bar/launcher or `swaybg`.
- `PartOf = [ "hyprland-session.target" ]` ensures Quickshell stops cleanly when you log out instead of crash-looping against a dead Wayland socket and hitting systemd's start limit on re-login.

## Adding a New Host

1. Copy the template:
   ```sh
   cp -r hosts/_template hosts/<name>
   ```
2. Replace `hosts/<name>/hardware-configuration.nix` on the target machine:
   ```sh
   sudo nixos-generate-config --show-hardware-config > hosts/<name>/hardware-configuration.nix
   ```
3. Add `<name> = mkNixos { hostName = "<name>"; };` in `flake.nix` (add `extraModules` for `nixos-hardware` if applicable).
4. Add a host age recipient to `.sops.yaml` if the host needs encrypted secrets.
5. Deploy with:
   ```sh
   nh os switch ~/nixos -- -H <name>
   ```

## CI Verification

`.github/workflows/nix.yml` runs on every push and PR:
- `nix flake check --no-build`
- Evaluates `nixosConfigurations.nixos` and `nixosConfigurations.framework`
- Dry-run builds both system toplevel derivations
