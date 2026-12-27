# Desktop Guide

The desktop runs **Hyprland** (Lua config in `home/gui/hyprland.nix`) with a custom **Quickshell** shell (`home/gui/quickshell/main`) and matching **lock screen** (`home/gui/quickshell/lock`) and **greetd login screen** (`modules/nixos/greeter/shell.qml`).

## Top Bar

The bar is organized into **left**, **centre**, and **right** sections. Hold **`SUPER`** and drag any widget to reorder it or move it into another section. Layout, tray order, pinned/hidden tray items, and drawer state persist in `~/.local/state/dotfiles/bar.json`.

| Widget | Left Click | Right Click | Middle / Scroll |
| --- | --- | --- | --- |
| NixOS logo | System quick menu | — | — |
| Workspaces | Switch workspace | — | — |
| Clock | Calendar + Google Calendar | World clock panel | — |
| Media | Play / pause | Rich Media popup (art, seek, shuffle/loop, player switcher) | Middle: next · Scroll: prev / next |
| System tray chevron | Toggle collapsible drawer | **Manage tray** (pin beside chevron / hide) | — |
| Tray icons | App default action | Themed DBusMenu popup | Middle: secondary activate |
| Volume | Rich Audio popup (output/input pickers, mic, per-app sliders) | Mute | Scroll: output volume |
| Display | Display settings panel (brightness, scale, mode, rotation, arrangement) | — | — |
| Network | Rich Wi-Fi menu (signal, IP, link speed/band, captive portal, band pinning, DNS pills, connect/forget/share/speed test, password form) | `nmtui` | — |
| Weather | Forecast panel (hourly/daily, search location, unit toggle) | Notification with current conditions | Refresh |
| Status indicators | Active-only icons (DND, night light, keep awake, reminders, recording with mic glow, remote session); hover reveals inactive toggles inline; click acts on the icon | — | — |
| AI agents | Agent usage & limits panel | Refresh collector | — |
| Time Machine | Backup status, on-demand run and snapshot restore browser | Refresh status | — |
| Bluetooth | Bluetooth devices menu | `bluetui` | — |
| AirPods (Pods) | Battery, listening modes, adaptive slider, CA, One-Bud ANC, ear detection | Cycle listening mode | Shown only while connected or broadcasting |
| Tailscale | Status, peers, exit nodes, copy IP/DNS | Toggle up / down | — |
| Battery | Charge & power profile menu | — | Laptops only |
| Notifications | Notification centre | Do Not Disturb | — |
| Power | Power menu (Lock / Suspend / Log out / Reboot / Shut down) | — | — |

## Plugin Architecture

The shell discovers plugins from `home/gui/quickshell/main/plugins/*/manifest.json` at startup and has no hardcoded plugin list. Each plugin declares `kinds` (`panel`, `overlay`, `bar-widget`, `service`, or `bar`) and one or more entry points; built-in shell pieces are also registered as `builtin: true` manifests so tooling can list them without the plugin host re-instantiating them. See `home/gui/quickshell/main/plugins/README.md` for the manifest schema.

- Shared IPC target: **`qs -c main ipc call plugins open|close|toggle|call|callArg|list|rescan ...`**. `toggle <id>` opens/closes a panel/overlay (or a service exposing open/close), `call <id> <action>` invokes a method on a loaded panel, service or bar widget, and `rescan` picks up newly added plugin directories without restarting Quickshell.
- Panels and overlays are lazy: a plugin's QML is only instantiated on first summon; services mount while enabled. Bar widgets inherit `Ui/BarWidget.qml` and participate in **`SUPER`+drag** reordering like built-ins.
- User overrides live in `~/.config/quickshell/shell.json` (watched live): per-plugin `disabledPlugins[]` / `plugins[]`, explicit `bar.layout.{left,center,right}` placements, and per-widget settings objects. The persisted drag layout in `~/.local/state/dotfiles/bar.json` keeps priority for existing widget order.
- The shell also exposes the existing IPC targets (`launcher`, `calendar`, `quicksettings`, `notifications`, `power`, `cheatsheet`, `clock`, `osd`) alongside the shared plugin target.
- Bar popups open under their own icon, also when opened by a shortcut, and opening one closes the others. `Ui.qml` keeps track of this; new popups should use `DetailPanel`, or `Ui/BarPopover` in a plugin.
- The first-login card can be opened again with `qs -c main ipc call welcome open`.
- `tests/shell_models.js` checks the shell's plain JavaScript (part of the unit tests). `nix build --impure -L -f tests/shell-vm.nix` runs the whole shell in a VM: admin prompts, launcher, and every popup by keyboard.
- Bundled plugins added in Phases 1–4: **reminders**, **clipboard**, **weather**, **monitor**, **speedtest**, **wifi-qr**, **indicators**, **world-clock**, **agents**, **time-machine**, and **dock**.

## Reminders (`SUPER+Alt+R`)

Opens the two-step reminder overlay (minutes, then optional message). The `reminder` helper schedules a transient wall-clock systemd user timer (a reminder due during suspend fires on wake); when it fires it sends a desktop notification. Pending reminders are also shown in the indicator strip; `reminder now` (bound to **`SUPER+Ctrl+Alt+T`**) shows the current time and week, and `qs -c main ipc call plugins toggle reminders` toggles the same overlay.

## Screenshots, Screen Recording, OCR & Color Picker

Screenshots use the native screenshot and annotation overlay (`omasnap`) through the `screenshot` wrapper, with tesseract OCR and hyprpicker for the text and colour shortcuts:

- **`SUPER+Shift+S`** (or **`Print`**) — open the screenshot overlay: drag a region, click a window, or click empty monitor space for the whole monitor. Captures save to `~/Pictures/Screenshots`, copy to the clipboard, and show a preview with Pin and Edit controls; the overlay also has a full annotation editor, scroll capture, OCR, redaction, and backdrop tools.
- **`SUPER+Print`** — open the overlay in freeform region selection mode.
- **`Shift+Print`** — quick full-screen capture, saved to `~/Pictures/Screenshots`, copied to the clipboard, and announced with a thumbnail notification.
- **`SUPER+Shift+Print`** — capture a region, OCR it with tesseract, copy the recognised text to the clipboard and show a notification.
- **`SUPER+Alt+Print`** — pick a colour from the screen with hyprpicker, copy the hex value and show a notification.
- The overlay chrome follows the active desktop theme live (`~/.local/state/dotfiles/theme/colors.toml`) and its config lives in `~/.config/omasnap/omasnap.conf`.

Screen recording uses `screenrec` (wf-recorder + slurp, PipeWire/PulseAudio mixing for audio, and a live webcam preview when requested):

- **`SUPER+Shift+R`** or clicking the REC indicator toggles a region recording with no audio.
- **Screen + Mic** in the NixOS system menu / launcher (`screenrec --with-desktop-audio --with-microphone-audio`) records a region with desktop playback and microphone audio mixed into one track.
- **Screen + Webcam** in the NixOS system menu / launcher (`screenrec --with-desktop-audio --with-microphone-audio --with-webcam`) adds a borderless, pinned webcam preview in the bottom-right corner of the recording.
- **Stop Recording** stops and saves the clip under `~/Videos/Recordings` and notifies with the saved path. `--fullscreen` records the focused monitor, `--webcam-size=small|medium|large` sizes the camera overlay, and `--status` exits 0 while recording.
- The NixOS system menu and Quick Settings footer utility buttons use the direct helpers (`screenshot`, `lock-screen`, `power`) so they work independently of login-session lock routing.

## Clipboard Overlay (`SUPER+Shift+V`)

The clipboard plugin (backed by `cliphist` through `clipboard-ctl`) lists history entries, decodes image entries into cached thumbnails and large previews, filters entries matching a sensitive/password clipboard hint, copies text or images with the right MIME type, and supports per-entry delete plus confirmed clear-all. State is stored under the shell's XDG state directory; the launcher also exposes clipboard search as a command.

## Wi-Fi Panel Extras & Wi-Fi Share QR

The Wi-Fi menu adds link speed, band, IP, captive portal, band pinning, DNS pills, share/forget actions, and a password form on top of the existing connect flow (`network-panel-ctl`). **`SUPER+Alt+W`** or the **Share** action opens the **Wi-Fi share QR** overlay (`wifi-qr` helper) showing the current network's QR code and credentials for quick phone joining.

## Bar Indicator Strip & Recording Glow

The `indicators` bar widget shows only active indicators (Do Not Disturb, night light, keep awake, reminders, recording, remote session); hovering reveals the inactive toggles inline on the strip so they can still be clicked, and the order stays fixed until the pointer leaves. Screen recording is folded in: while `wf-recorder` is running the REC indicator glows with the live PipeWire microphone peak level.

Night light uses the `night-light` helper shared by the indicator strip and the Quick Settings tile. The automatic `wlsunset` service cools at sunrise (`07:00`) and warms at sunset (`19:30`); during the day the indicator is off, and clicking it starts a warm 4000 K override immediately (`wlsunset-warm.service`). Either override (warm by day, off at night) lasts until the next sunrise or sunset, when `night-light-auto.timer` returns to the schedule; `update` or a new login does the same. `night-light status --json`, `night-light toggle`, `night-light auto` expose the same control from the CLI.

## Weather Widget & Forecast Panel

The weather bar widget (`SUPER`+drag to reposition) uses Open-Meteo for current conditions, hourly and daily forecasts. Clicking it pops a forecast card out directly beneath the widget (anchored to it wherever it sits on the bar, with a caret pointing back at it instead of a full-screen overlay). It supports IP location detection, editable city search, unit toggle, refresh, and a right-click notification summary. Location and unit persist in `~/.local/state/dotfiles/weather.json`. It is also reachable with `qs -c main ipc call plugins toggle weather`.

## Elsewhen World Clock (`SUPER+Alt+C`)

The **world-clock** panel shows a live list of cities with local time, date/day offset, UTC and relative offsets, and a real daylight strip (sunrise/sunset from the same solar model as the globe). The spinnable orthographic globe draws bundled coastlines, the day/night terminator with night shading, the moon phase marker, and city markers; drag to rotate, click a marker to select a city, and watch the selected city's time beside it.

- Add cities by searching the bundled catalogue (`cities.json`), remove with the row's **✕** (the last city is kept), reorder with **↑ / ↓**, and switch 12/24-hour time or UTC/home offsets.
- State persists in `~/.local/state/dotfiles/elsewhen.json`; `world-clock-probe` (packaged with bundled tzdata) supplies IANA offsets.
- Entry points: **`SUPER+Alt+C`**, right-click the bar clock (left-click still opens the calendar), or the **World Clock** launcher command. IPC: `qs -c main ipc call plugins toggle world-clock` and `qs -c main ipc call plugins call world-clock times`.

## AI Agent Usage & Limits (`SUPER+Alt+A`)

The **agents** panel collects Claude Code, Codex, OpenCode and OpenRouter usage locally through the packaged `agent-usage` helper and shows rate-limit meters with reset countdowns, today/7-day/30-day token totals, spend, balances, and a clear "Not configured"/"No data" state when a provider is absent.

- **Claude Code:** local transcripts in `~/.claude/projects` plus Anthropic's OAuth usage endpoint when a local sign-in exists.
- **Codex:** local rollout sessions in `~/.codex/sessions`, including rate-limit windows recorded by the CLI.
- **OpenCode:** read-only access to the local OpenCode SQLite store, plus OpenCode Go limits when a local key exists.
- **OpenRouter:** local OpenRouter sessions plus `/key` and `/credits` when an API/management key is already present in the environment or a supported local auth file.
- Credential values are only held in memory for provider requests and are **never printed, logged, persisted or copied into the repo**. The collector always emits valid JSON and degrades gracefully. A compact bar widget shows the fullest limit (or today's tokens) and hides itself when there is no data; clicking it pops the usage card out directly beneath the widget rather than opening a centered overlay.
- IPC: `qs -c main ipc call plugins toggle agents` and `qs -c main ipc call plugins call agents refresh`.

## Time Machine Backup Widget

The **time-machine** plugin replaces the old system-tray backup indicator with a bar widget and anchored panel for the nightly Restic backup:

- The bar icon stays quiet normally, pulses accent while a backup runs, and turns red with an exclamation badge after a failure. Hover shows when the last backup finished; clicking opens the panel and right-clicking refreshes status.
- The panel shows the destination's last run, failure reason, live progress (bytes, files and the prune/check phase), the next scheduled run, **Back Up Now** / **Stop This Backup** (with confirmation), and **Restore Files…**.
- The restore browser mounts snapshots read-only on demand (`restic-mount`), lists snapshots and source roots, lets you walk folders and filter with the keyboard (`↑`/`↓`, `Enter`, `Backspace`, typing), and restores the selected file or current folder into a fresh directory under `~/Restored` after confirmation. It never overwrites files in place; **Unmount Snapshots** releases the mount, as does leaving the panel closed for five minutes. A backup you stop yourself is shown as stopped, not failed.
- `restic-time-machine` reads status from systemd/journal and snapshots/restores from `/run/restic-mount/repository`; the panel/bar UI lives in `home/gui/quickshell/main/plugins/time-machine/`.
- IPC: `qs -c main ipc call plugins toggle time-machine` and `qs -c main ipc call plugins call time-machine refresh`.

## Dock & App Grid (`SUPER+Alt+D`, `SUPER+Alt+Shift+D`)

The **dock** plugin adds a themed glass app dock and a full-screen **app grid** without changing the existing launcher (**`SUPER+Space`**). The shelf uses the active desktop theme and is blurred behind by Hyprland.

- The dock sits on the bottom by default, stays clear of the top bar, and reserves its strip while it is out so tiled windows sit above it with the normal gaps. It shows the app-grid button, pinned apps, running apps, minimized windows, then **Downloads** and the **Trash**. Set to always visible, it also stays beside a maximized window.
- Icons swell under the pointer and push their neighbours aside. A **dot** marks each open window (up to three), the first stretched and coloured for the focused app. A **badge** counts an app's unread notifications until you look at the app. A starting app **bounces**.
- **Hover** an app for its name and a picture of each window, taken as the preview opens: click one to go to it, middle-click or `×` to close it.
- **Left-click** a running app to focus it (re-clicking cycles its windows; a minimized window comes back to the current workspace), or launch it when not running. **Scroll** over it to go through its windows. The pointer stays on the dock. **Middle-click** launches a new instance. **Right-click** lists its windows, its own actions (such as a private window), and new window, pin/unpin, **Open at Login**, minimize and quit. Login apps are opened by the dock, once per Hyprland session.
- **Drag** an icon along the dock to reorder it, or pull it off the dock to unpin it. **Drag the apps button** toward another screen edge to move the dock there (top is left to the bar). **Drag a divider** to resize the dock.
- **Drop files** on an app to open them in it, or on the Trash to throw them away. Right-click the Trash to empty it (asks once more). Click Downloads for a stack of the newest files.
- **Right-click the apps button** or a divider for dock settings: **Size**, **Magnification** (off, normal, large), **Minimize effect** (genie, scale, none), **Position** (bottom, left, right), **Visibility** (always visible, until a window opens, or only while the pointer is at the edge), **Background** (auto, glassy shelf, or clear icons), and whether **Downloads and Trash** show.
- **`SUPER+M`** minimizes the active window to the dock, where it waits as a small picture; clicking it, or its app, restores it. The window is drawn into the dock and back with the **genie** effect (shaders in `plugins/dock/shaders/`; the `.vert` says how to rebuild them). Turning the dock off returns parked windows to their workspaces.
- **`SUPER+Alt+D`** toggles the app grid: type to filter, use the arrows to move, **Enter** launches, **Esc** clears the search or closes, drag an app toward the dock to pin it, and **right-click** any app to open it or pin/unpin it. The focused app shows its generic name beneath the label.
- **`SUPER+Alt+Shift+D`** (or the **Toggle Dock** launcher command / IPC) shows or hides the dock.
- Dock settings and pinned order persist in `~/.local/state/dotfiles/dock.json` (`enabled`, `position`, `visibility`, `background`, `iconSize`, `magnification`, `places`, `minimizeEffect`, `openAtLogin`, `pinned`).
- IPC: `qs -c main ipc call plugins toggle dock` (app grid), `qs -c main ipc call plugins call dock toggleEnabled` (dock), `qs -c main ipc call plugins callArg dock togglePin <desktop-id>`, and `setDockPosition` / `setDockVisibility` / `setDockBackground` / `setIconSize` / `setMagnification` / `setMinimizeEffect`, `toggleLogin <desktop-id>`.

## Bar Clock Resync After Wake & Shell Restart Cover

- The bar clock uses an epoch-based wall-clock timer (`WallClock.qml`). A systemd user timer with `OnClockChange=yes` and `OnTimezoneChange=yes` runs `quickshell-clock-resync` to re-read the clock after suspend resume, NTP steps or timezone changes; `hypridle` also calls it in `after_sleep_cmd`.
- The short-lived **restart cover** (`config "cover"`) holds a still of each output over the desktop while the Quickshell service swaps, so restarts and theme reloads do not flash the wallpaper. It skips logout/shutdown/manual stops and fades out when the new shell touches its runtime-ready file.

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

Click the clock (or run `qs -c main ipc call calendar toggle`) for a two-pane US Sunday-first calendar backed by **`gcalcli`**. Right-click the clock opens the **World clock** panel instead.

- Event dots (up to 3) mark days with events.
- Selected day shows all-day and 12-hour timed events, calendar name, location, and clickable **Join** / **Open** links.
- Quick-add box at the bottom accepts natural language (`Lunch Friday 12pm`).
- Keys: `←→↑↓` day · `[` / `]` or `PgUp`/`PgDn` month · `t`/`Home` today · `r` refresh · `Esc` close.
- First-time auth: click **Run gcalcli init** (then save the token to sops with `./scripts/sync-gcal-secret.sh`).

## Authentication & Lock Screen

- **`sudo`** is routed through systemd's **`run0`** (`run0-sudo-shim`), so privilege prompts open the themed **Quickshell Polkit dialog** with a pulsing fingerprint scanner and password fallback. Auth is cached per session (`persistentAuth.enable = true`).
- Quickshell is built with a one-line patch (`flake.nix`) so that two admin prompts at the same time are both answered. If a later version changes that line, the build log warns and the patch can be reviewed or dropped.
- **`SUPER+Escape`** (or idle timeout: 5m lock / 6m display off / 30m suspend) opens the Quickshell lock screen with 12-hour US clock, animated wallpaper wash, pulsing fingerprint scanner, and password fallback. Locking is requested before suspend (including lid close) and waits until the ext-session-lock covers every output; on wake the lock screen refreshes its clock and restarts auth before the display is turned back on. It runs as `lock-screen.service`, which restarts it after a crash and leaves it alone during `update`. If it cannot start, `lock-screen` locks with swaylock instead and says so; if that fails too, a critical notification warns that the screen is not locked. A typed password is cleared after 30 seconds, animations rest after a few seconds, and four fingerprints that do not match turn the sensor off until the next unlock or wake. Check `journalctl --user -u lock-screen` for problems; `tests/lock-screen-vm.nix` tests all of this.
- **Greeter** (`modules/nixos/greeter/shell.qml`) skips clunky dropdowns: defaults to `anastasia` + `Hyprland` with the password box immediately focused. Click the username below the input to switch users; Reboot / Power Off pills sit at the bottom.

## File Manager

- **Strata** (`SUPER+Shift+F`) opens folders, answers "open file location", and provides Open/Save dialogs through the desktop portal, with GTK as the fallback.
- Apps that draw their own file dialogs instead of using the portal are unaffected. Firefox and Zen are switched to the portal in `home/gui/firefox-policies.nix`; `update` restarts `xdg-desktop-portal` so FileChooser backend changes (Strata first, GTK fallback) apply without logging out.

## Web Apps

- **X** (`SUPER+Shift+X` or the **X** launcher entry) opens `https://x.com` in a frameless Chromium app window (`--app`) with its own profile in `~/.local/share/x-webapp`.
- X tiles and behaves like a normal window; press `SUPER+F` for fullscreen and `SUPER+W` to close. Relaunching it focuses the existing window instead of opening a duplicate. Sign in once on first launch; the session persists across restarts. More web apps can be added with `webapp <app-id> <url>` in `home/gui/webapps.nix`.
- Links in X to sites outside `x.com`/`twitter.com` open in Zen through a bundled Chromium extension and native messaging host; sign-in providers stay in the app. Close and reopen the X window after updating so Chromium loads the extension.

## Keyboards and Mice

- **Bazecor** configures Dygma keyboards, **Solaar** Logitech devices. Both work without root; replug a device (or its receiver) once after they are first installed.
- Solaar applies its saved settings while it runs. To have it always do so, with a tray icon, set `programs.solaar.userService.enable = true` and `window = "hide"`.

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

- The **display icon** in the bar or **`SUPER+Shift+M`** opens the per-display panel under that icon: brightness (internal backlight or external DDC/CI when available), scale presets, resolution/refresh rate, rotation, mirror/extend and drag/button positioning. Scale, resolution, refresh and rotation changes ask to be kept and revert after 15 seconds, or when the panel closes. Changes apply with `hyprctl` and persist by EDID identity in `~/.local/state/dotfiles/monitors/settings`, which Hyprland reapplies on config reload and hotplug. The Quick Settings brightness slider is unchanged.
- Changing the scale, resolution or rotation of one display moves the others with it, so they never overlap or leave a gap. Displays that are switched off are left out of the arrangement.
- **`SUPER+Alt+S`** or **Speed test** in the Wi-Fi menu opens the speed-test overlay (LibreSpeed via `speedtest-stream`). Dismissing it stops the transfers.

## Hyprspace Overview & Touchpad Gestures

- **`SUPER+G`** or **4-finger swipe up** toggles the translucent **Hyprspace** workspace overview (bar stays fixed in place).
- **3-finger ← / →:** workspace swipe (1:1).
- **3-finger ↑ / ↓:** launcher / quick settings.
- **4-finger ← / →:** move active window to adjacent workspace.
- **4-finger ↓:** toggle fullscreen.
- **4-finger ↑ + `SUPER`:** toggle floating.
- **4-finger pinch:** live cursor zoom.
