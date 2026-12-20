#!/usr/bin/env python3
"""Runtime theme switcher (Omarchy-style): one palette drives GNOME/GTK,
Qt (via GTK), Ghostty, kitty, tmux, Neovim, btop and the wallpaper."""
import json
import os
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
XDG_CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
XDG_STATE = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state"))

STATE_FILE = XDG_STATE / "themes" / "current"
THEMES_FILE = XDG_CONFIG / "themes" / "themes.json"

GNOME_ACCENTS = {
    "blue": "#3584e4",
    "teal": "#2190a4",
    "green": "#3a944a",
    "yellow": "#c88800",
    "orange": "#ed5b00",
    "red": "#e62d42",
    "pink": "#d56199",
    "purple": "#9141ac",
    "slate": "#6f8396",
}


def hex_to_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def nearest_accent(accent):
    rgb = hex_to_rgb(accent)
    return min(
        GNOME_ACCENTS,
        key=lambda n: sum((a - b) ** 2 for a, b in zip(rgb, hex_to_rgb(GNOME_ACCENTS[n]))),
    )


def run(cmd):
    try:
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def gset(schema, key, value):
    run(["gsettings", "set", schema, key, value])


def base16(c):
    return {
        "base00": c["background"],
        "base01": c["color0"],
        "base02": c["color8"],
        "base03": c["color8"],
        "base04": c["color7"],
        "base05": c["foreground"],
        "base06": c["color15"],
        "base07": c["color15"],
        "base08": c["color1"],
        "base09": c["color3"],
        "base0A": c["color3"],
        "base0B": c["color2"],
        "base0C": c["color6"],
        "base0D": c["accent"],
        "base0E": c["color5"],
        "base0F": c["color9"],
    }


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def apply_theme(name, data, mini, reload_apps=True):
    c = data["colors"]
    light = data["light"]
    pal = base16(c)

    # Ghostty (included from ~/.config/ghostty/config via config-file)
    ghostty = [
        f"background = {c['background']}",
        f"foreground = {c['foreground']}",
        f"cursor-color = {c['cursor']}",
        f"cursor-text = {c['background']}",
        f"selection-background = {c['selection_background']}",
        f"selection-foreground = {c['selection_foreground']}",
    ]
    ghostty += [f"palette = {i}={c[f'color{i}']}" for i in range(16)]
    write(XDG_CONFIG / "ghostty" / "theme.conf", "\n".join(ghostty) + "\n")

    # kitty (included from ~/.config/kitty/kitty.conf)
    kitty = [
        f"foreground {c['foreground']}",
        f"background {c['background']}",
        f"selection_foreground {c['selection_foreground']}",
        f"selection_background {c['selection_background']}",
        f"cursor {c['cursor']}",
        f"cursor_text_color {c['background']}",
        f"active_border_color {c['accent']}",
        f"active_tab_background {c['accent']}",
    ]
    kitty += [f"color{i} {c[f'color{i}']}" for i in range(16)]
    write(XDG_CONFIG / "kitty" / "theme.conf", "\n".join(kitty) + "\n")

    # tmux catppuccin custom flavour
    tmux_theme = [
        f'thm_bg="{c["background"]}"',
        f'thm_fg="{c["foreground"]}"',
        f'thm_cyan="{c["color6"]}"',
        f'thm_black="{c["color0"]}"',
        f'thm_gray="{c["color8"]}"',
        f'thm_magenta="{c["color5"]}"',
        f'thm_pink="{c["color13"]}"',
        f'thm_red="{c["color1"]}"',
        f'thm_green="{c["color2"]}"',
        f'thm_yellow="{c["color3"]}"',
        f'thm_blue="{c["color4"]}"',
        f'thm_orange="{c["color9"]}"',
        f'thm_black4="{c["color8"]}"',
    ]
    write(
        XDG_CONFIG / "tmux" / "themes" / "dotfiles.tmuxtheme",
        "\n".join(tmux_theme) + "\n",
    )
    tmux_conf = [
        "set -gu @catppuccin_application_color",
        "set -gu @catppuccin_directory_color",
        "set -gu @catppuccin_date_time_color",
        f'set -g status-style "bg={c["background"]},fg={c["foreground"]}"',
        f'set -g message-style "fg={c["color6"]},bg={c["color8"]},fill={c["color8"]},align=centre,width=50%"',
        f'set -g message-command-style "fg={c["color6"]},bg={c["color8"]},fill={c["color8"]},align=centre,width=50%"',
        f'set -g pane-border-style "fg={c["color8"]},bg=default"',
        f'set -g pane-active-border-style "fg={c["accent"]},bg=default"',
    ]
    write(XDG_CONFIG / "tmux" / "theme.conf", "\n".join(tmux_conf) + "\n")

    # Neovim (read by lua/plugins/colorscheme.lua): use the theme's dedicated
    # colorscheme plugin spec when it has one, else fall back to mini.base16.
    if data.get("neovim", "").strip():
        nvim_lua = data["neovim"]
    else:
        lua = [
            "return {",
            f'  name = "{name}",',
            f'  mini = "{mini}",',
            "  palette = {",
        ]
        lua += [f'    {k} = "#{v.lstrip("#")}",' for k, v in pal.items()]
        lua += ["  },", "}", ""]
        nvim_lua = "\n".join(lua)
    write(XDG_CONFIG / "nvim" / "dotfiles-theme.lua", nvim_lua)

    # btop
    if data.get("btop"):
        write(XDG_CONFIG / "btop" / "themes" / "current.theme", data["btop"])

    # GNOME / GTK / Qt (Qt uses the GTK3 platform theme)
    mode = "prefer-light" if light else "prefer-dark"
    gtk_theme = "adw-gtk3" if light else "adw-gtk3-dark"
    icon_theme = "Papirus-Light" if light else "Papirus-Dark"
    gset("org.gnome.desktop.interface", "color-scheme", mode)
    gset("org.gnome.desktop.interface", "gtk-theme", gtk_theme)
    gset("org.gnome.desktop.interface", "icon-theme", icon_theme)
    gset("org.gnome.desktop.interface", "accent-color", nearest_accent(c["accent"]))

    # Theme wallpaper (first non-logo image from the Omarchy set)
    wp_dir = HOME / "Pictures" / "Wallpapers" / "omarchy" / name
    if wp_dir.is_dir():
        imgs = sorted(
            p
            for p in wp_dir.iterdir()
            if p.suffix.lower() in {".png", ".jpg", ".jpeg", ".webp"}
            and p.name != "omarchy.png"
        )
        if imgs:
            uri = "file://" + str(imgs[0])
            gset("org.gnome.desktop.background", "picture-uri", uri)
            gset("org.gnome.desktop.background", "picture-uri-dark", uri)

    if reload_apps:
        run(["pkill", "-USR2", "-x", "ghostty"])
        run(["pkill", "-USR1", "-x", "kitty"])
        for opt in (
            "@catppuccin_application_color",
            "@catppuccin_directory_color",
            "@catppuccin_date_time_color",
        ):
            run(["tmux", "set-option", "-gu", opt])
        run(["tmux", "source-file", str(XDG_CONFIG / "tmux" / "tmux.conf")])


def load_themes():
    doc = json.loads(THEMES_FILE.read_text())
    return doc["themes"], doc["default"], doc["mini"]


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    init = "--init" in sys.argv
    quiet = "--quiet" in sys.argv or init
    restore = "--restore" in sys.argv

    themes, default, mini = load_themes()
    saved = default
    if STATE_FILE.exists():
        saved = STATE_FILE.read_text().strip() or default
    if saved not in themes:
        saved = default

    if init or restore:
        STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
        STATE_FILE.write_text(saved + "\n")
        apply_theme(saved, themes[saved], mini, reload_apps=not init)
        if not quiet:
            print(f"theme: {saved}")
        return

    if not args:
        for t in sorted(themes):
            mark = "*" if t == saved else " "
            print(f"{mark} {t}")
        return

    name = args[0]
    if name not in themes:
        print(
            f"unknown theme '{name}'\navailable: {' '.join(sorted(themes))}",
            file=sys.stderr,
        )
        sys.exit(2)

    STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
    STATE_FILE.write_text(name + "\n")
    apply_theme(name, themes[name], mini, reload_apps=True)
    if not quiet:
        print(f"theme: {name}")


if __name__ == "__main__":
    main()
