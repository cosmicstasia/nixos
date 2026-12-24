# Dynamic Theme Engine

One palette drives the entire desktop and terminal environment without rebuilding NixOS.

## Commands

```sh
theme                           # list all 19 themes (* marks active)
theme tokyo-night               # switch theme live and persist selection
theme --next-wallpaper          # cycle wallpaper for the current theme
theme --wallpaper ~/pic.png     # pick a specific wallpaper for the current theme
theme --restore                 # re-apply saved theme & start swaybg
theme --init                    # regenerate files without restarting apps
```

You can also switch themes visually via **`SUPER+Ctrl+T`** (theme picker shows wallpaper thumbnail, mini bar/window mockup, 8-colour swatch strip, light/dark label, and wallpaper count) or cycle wallpapers from the NixOS bar menu / launcher (`Next Wallpaper`) / theme `Ctrl+K` actions.

## What Gets Themed

| Target | Location | Live reload |
| --- | --- | --- |
| Quickshell (bar, popups, launcher, lock screen) | `~/.config/quickshell/theme.json` | Yes (180ms `ColorAnimation`) |
| Hyprland + Hyprspace | `~/.config/hypr/theme.lua` | Yes (`hyprctl reload`) |
| Wallpaper | `~/.local/state/themes/wallpaper` | Yes (flicker-free `swaybg` swap) |
| Greetd login screen | `/var/lib/greetd-theme/{theme.json,wallpaper,background.*}` | Next login/logout |
| Ghostty | `~/.config/ghostty/theme.conf` | Yes (`SIGUSR2`) |
| kitty | `~/.config/kitty/theme.conf` | Yes (`SIGUSR1`) |
| btop | `~/.config/btop/themes/current.theme` | Yes (`SIGUSR2`) |
| tmux | `~/.config/tmux/{theme.conf,themes/dotfiles.tmuxtheme}` | Yes (`tmux source-file`) |
| herdr | `~/.config/herdr/config.toml` (rendered from `config.base.toml`) | Yes (`herdr server reload-config`) |
| OpenCode | `~/.config/opencode/themes/desktop.json`, `theme.name` in `cli.json` | Yes (`SIGUSR2` to open TUIs) |
| Zed | `~/.config/zed/themes/desktop.json` | Yes (watches the file) |
| VS Code | `~/.config/vscode-theme/desktop.json` (via the local extension in `home/gui/vscode.nix`) | Yes (`_watch`) |
| Strata | `~/.config/strata/themes/desktop.toml`, `theme` in `settings.toml` | Yes (watches the file) |
| Emacs | `~/.config/emacs/{desktop-palette.el,current-theme}` | Yes (via `emacsclient`) |
| GTK3 / GTK4 / libadwaita / Qt | `~/.config/gtk-{3.0,4.0}/gtk*.css` + `gsettings` | New windows / apps |
| Neovim | `~/.config/nvim/dotfiles-theme.lua` | New instances |
| Helix | `~/.config/helix/themes/desktop.toml` | Yes (`SIGUSR1` reloads theme) |
| yazi & bat | `~/.config/yazi/{theme.toml,desktop.tmTheme}`, `~/.config/bat/themes/desktop.tmTheme` | New instances (rebuilds bat cache on change) |
| Starship | `~/.config/starship.toml` | Next prompt |

All generated files are written atomically (`.tmp` + `os.replace`) so file watchers never read half-written output.

## Contrast Ramps

`home/gui/theme/theme.py` derives `base01`–`base04` perceptually between `background` and `foreground` (9%, 18%, 44%, 68%) so every dark and light theme keeps crisp, monotonic UI contrast regardless of how its ANSI palette orders `color0`/`color7`/`color8`.

## Adding a Theme

1. Create `themes/<name>/colors.toml` with `background`, `foreground`, `accent`, `cursor`, `selection_background`, `selection_foreground`, and `color0`–`color15`.
2. Optional: add `themes/<name>/light.mode` (empty marker file for light themes), `btop.theme`, and `neovim.lua`.
3. Add at least one `.jpg`, `.png`, or `.webp` image in `wallpapers/<name>/`.
4. Run `update` (the theme appears automatically in `theme` and `SUPER+Ctrl+T`).
