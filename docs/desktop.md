# Desktop Guide

The desktop runs **Hyprland** (Lua config in `home/gui/hyprland.nix`) with a custom **Quickshell** shell (`home/gui/quickshell/main`) and matching **lock screen** (`home/gui/quickshell/lock`) and **greetd login screen** (`modules/nixos/greeter/shell.qml`).

## Top Bar

The bar is organized into **left**, **centre**, and **right** sections. Hold **`SUPER`** and drag any widget to reorder it or move it into another section. Layout, tray order, pinned/hidden tray items, and drawer state persist in `~/.local/state/dotfiles/bar.json`.

| Widget | Left Click | Right Click | Middle / Scroll |
| --- | --- | --- | --- |
| NixOS logo | System quick menu | — | — |
| Workspaces | Switch workspace | — | — |
| Clock | Calendar + Google Calendar | — | — |
| Media | Play / pause | Rich Media popup (art, seek, shuffle/loop, player switcher) | Middle: next · Scroll: prev / next |
| System tray chevron | Toggle collapsible drawer | **Manage tray** (pin beside chevron / hide) | — |
| Tray icons | App default action | Themed DBusMenu popup | Middle: secondary activate |
| Volume | Rich Audio popup (output/input pickers, mic, per-app sliders) | Mute | Scroll: output volume |
| Network | Rich Wi-Fi menu (signal, IP, link speed/band, captive portal, band pinning, DNS pills, connect/forget/share/speed test, password form) | `nmtui` | — |
| Weather | Forecast panel (hourly/daily, search location, unit toggle) | Notification with current conditions | Refresh |
| Status indicators | Active-only icons (DND, night light, keep awake, reminders, recording with mic glow, remote session); hover reveals inactive toggles; click acts on the icon | — | — |
| Bluetooth | Bluetooth devices menu | `bluetui` | — |
| AirPods (Pods) | Battery, listening modes, adaptive slider, CA, One-Bud ANC, ear detection | Cycle listening mode | Shown only while connected or broadcasting |
| Tailscale | Status, peers, exit nodes, copy IP/DNS | Toggle up / down | — |
| Battery | Charge & power profile menu | — | Laptops only |
| Notifications | Notification centre | Do Not Disturb | — |
| Power | Power menu (Lock / Suspend / Log out / Reboot / Shut down) | — | — |

## Launcher (`SUPER+Space`)

Raycast-style unified root search covering apps, files, system commands, calculator & unit conversions, clipboard history (`SUPER+Shift+V`), emoji picker, web search fallback, and theme switcher (`SUPER+Ctrl+T`).

- Ranks using frecency + learned query aliases.
- **Files:** names and folders across the home folder, searched through the `fileindex` daemon (safe Rust, standard library only: `#![forbid(unsafe_code)]` in `pkgs/fileindex/src/`). It indexes the home folder, skipping hidden paths, symlinks, and heavy build folders (`node_modules`, `target`, `__pycache__`), rescans every 5 s, and keeps the index in `~/.local/state/dotfiles/fileindex/index.bin`. Several words narrow the path, e.g. `docs theming`. Run "Search Files" (or `qs -c main ipc call launcher files`) for files only.
- **File contents:** "Search File Contents" (or `qs -c main ipc call launcher contents`) searches the text of indexed UTF-8 files up to 2 MiB using an inverted token index. Prefix matching is case-insensitive and all words must match; results show the matching line and snippet, e.g. `battery threshold`.
- **`Enter`** opens a file, **`Ctrl+Enter`** shows it in Strata.
- **`Ctrl+K`** opens the action panel for the selected result (pin, copy command, cycle theme wallpaper, delete clipboard entry).
- **`Ctrl+Shift+F`** pins/unpins a favorite.
- **`Ctrl+1…9`** quick-picks a result.

## Notifications

- Quickshell owns `org.freedesktop.Notifications` and draws cards as grouped decks on the focused output. Hover a deck to expand it; left-click activates the card (click command, app action, window/source focus or link), while right/middle-click or the hover close button dismisses it.
- Cards support app/image icons, safe body markup and clickable links, verification-code detection with **Copy code** (kept out of clipboard history and cleared after a minute), sender action buttons and transient/restored rows.
- **`SUPER+N`** opens the history centre, **`SUPER+Shift+N`** toggles Do Not Disturb, **`SUPER+Alt+N`** replays recent cards on the deck, and **`SUPER+Ctrl+N`** gives the deck keyboard control (`j`/`k`, `1`–`9`, `Enter`, `Delete`, `Esc`). DND and fullscreen windows silence ordinary cards while still recording them in history; critical battery/CLI alerts, user confirmations and verification codes get through.
- State persists in `~/.local/state/dotfiles/notifications/{live,history,quiet}.json` (0600, private directory).

## Calendar & Google Calendar

Click the clock (or run `qs -c main ipc call calendar toggle`) for a two-pane US Sunday-first calendar backed by **`gcalcli`**.

- Event dots (up to 3) mark days with events.
- Selected day shows all-day and 12-hour timed events, calendar name, location, and clickable **Join** / **Open** links.
- Quick-add box at the bottom accepts natural language (`Lunch Friday 12pm`).
- Keys: `←→↑↓` day · `[` / `]` or `PgUp`/`PgDn` month · `t`/`Home` today · `r` refresh · `Esc` close.
- First-time auth: click **Run gcalcli init** (then save the token to sops with `./scripts/sync-gcal-secret.sh`).

## Authentication & Lock Screen

- **`sudo`** is routed through systemd's **`run0`** (`run0-sudo-shim`), so privilege prompts open the themed **Quickshell Polkit dialog** with a pulsing fingerprint scanner and password fallback. Auth is cached per session (`persistentAuth.enable = true`).
- **`SUPER+Escape`** (or idle timeout: 5m lock / 6m display off / 30m suspend) opens the Quickshell lock screen with 12-hour US clock, animated wallpaper wash, pulsing fingerprint scanner, and password fallback. Locking is requested before suspend (including lid close) and waits until the ext-session-lock covers every output; on wake the lock screen refreshes its clock and restarts auth before the display is turned back on.
- **Greeter** (`modules/nixos/greeter/shell.qml`) skips clunky dropdowns: defaults to `anastasia` + `Hyprland` with the password box immediately focused. Click the username below the input to switch users; Reboot / Power Off pills sit at the bottom.

## File Manager

- **Strata** (`SUPER+Shift+F`) opens folders, answers "open file location", and provides Open/Save dialogs through the desktop portal, with GTK as the fallback.
- Apps that draw their own file dialogs instead of using the portal are unaffected. Firefox and Zen are switched to the portal in `home/gui/firefox-policies.nix`.

## Web Apps

- **X** (`SUPER+Shift+X` or the **X** launcher entry) opens `https://x.com` in a frameless Chromium app window (`--app`) with its own profile in `~/.local/share/x-webapp`.
- X tiles and behaves like a normal window; press `SUPER+F` for fullscreen and `SUPER+W` to close. Relaunching it focuses the existing window instead of opening a duplicate. Sign in once on first launch; the session persists across restarts. More web apps can be added with `webapp <app-id> <url>` in `home/gui/webapps.nix`.

## Notion

- The official Notion Linux desktop build is installed as `notion-desktop` from `pkgs/notion-desktop.nix` and appears as **Notion** in the launcher.
- It is pinned to the current upstream release tarball/hash in that package file until Notion Desktop lands in nixpkgs.

## ArtCraft Launcher

- `artcraft-launcher` installs, updates and opens the Craft apps (PhotoCraft, FilmCraft, ...).
- Apps are installed as AppImages in `~/Applications` with their own menu entries; `programs.appimage.binfmt` lets them (and any other AppImage) run directly.
- The apps are managed by the launcher, not by Nix. The launcher itself is pinned in `pkgs/artcraft-launcher.nix`: bump `version` and `sha256` (from the release's `SHA256SUMS.txt`).

## Hermes Desktop

- Hermes Agent and Hermes Desktop come from the official `NousResearch/hermes-agent` flake (`hermes-agent` input + upstream Home Manager module), built from source with the Nix-built agent runtime instead of wrapping the AppImage.
- Pinned to a tagged release; `upgrade` bumps Hermes Agent and Strata via `./scripts/update-tag-pins.sh` before updating all inputs and switching. To bump only the tags without switching, run `./scripts/update-tag-pins.sh`.

## Superwhisper Dictation

- Installed from the official `superultrainc/superwhisper-linux-releases` flake and Home Manager module (`superwhisper.service`).
- **`Alt+Space`** toggles dictation (`superwhisper record`).
- Configure Cloud vs Offline models with `superwhisper settings`.

## Display & Speed Test

- **`SUPER+Shift+M`** opens the per-display panel: brightness (internal backlight or external DDC/CI when available), scale presets, resolution/refresh rate, rotation, mirror/extend and drag/button positioning. Changes apply with `hyprctl` and persist by EDID identity in `~/.local/state/dotfiles/monitors/settings`, which Hyprland reapplies on config reload and hotplug. The Quick Settings brightness slider is unchanged.
- **`SUPER+Alt+S`** or **Speed test** in the Wi-Fi menu opens the speed-test overlay (LibreSpeed via `speedtest-stream`). Dismissing it stops the transfers.

## Hyprspace Overview & Touchpad Gestures

- **`SUPER+G`** or **4-finger swipe up** toggles the translucent **Hyprspace** workspace overview (bar stays fixed in place).
- **3-finger ← / →:** workspace swipe (1:1).
- **3-finger ↑ / ↓:** launcher / quick settings.
- **4-finger ← / →:** move active window to adjacent workspace.
- **4-finger ↓:** toggle fullscreen.
- **4-finger ↑ + `SUPER`:** toggle floating.
- **4-finger pinch:** live cursor zoom.
