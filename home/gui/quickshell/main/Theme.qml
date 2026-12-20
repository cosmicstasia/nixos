// Active theme's base16 palette, used across the shell as Theme.base00 etc.
// The palette is written to ~/.config/quickshell/theme.json by `theme`.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string font: "JetBrainsMono Nerd Font"

    property var palette: ({
        base00: "#1e1e2e",
        base01: "#313244",
        base02: "#45475a",
        base03: "#6c7086",
        base04: "#a6adc8",
        base05: "#cdd6f4",
        base06: "#f5e0dc",
        base07: "#b4befe",
        base08: "#f38ba8",
        base09: "#fab387",
        base0A: "#f9e2af",
        base0B: "#a6e3a1",
        base0C: "#94e2d5",
        base0D: "#89b4fa",
        base0E: "#cba6f7",
        base0F: "#f2cdcd"
    })

    readonly property color base00: palette.base00 || "#1e1e2e"
    readonly property color base01: palette.base01 || "#313244"
    readonly property color base02: palette.base02 || "#45475a"
    readonly property color base03: palette.base03 || "#6c7086"
    readonly property color base04: palette.base04 || "#a6adc8"
    readonly property color base05: palette.base05 || "#cdd6f4"
    readonly property color base06: palette.base06 || "#f5e0dc"
    readonly property color base07: palette.base07 || "#b4befe"
    readonly property color base08: palette.base08 || "#f38ba8"
    readonly property color base09: palette.base09 || "#fab387"
    readonly property color base0A: palette.base0A || "#f9e2af"
    readonly property color base0B: palette.base0B || "#a6e3a1"
    readonly property color base0C: palette.base0C || "#94e2d5"
    readonly property color base0D: palette.base0D || "#89b4fa"
    readonly property color base0E: palette.base0E || "#cba6f7"
    readonly property color base0F: palette.base0F || "#f2cdcd"

    FileView {
        id: themeFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/quickshell/theme.json"
        watchChanges: true
        printErrors: false
        onLoaded: {
            try {
                const p = JSON.parse(text());
                if (p && p.base00)
                    root.palette = p;
            } catch (e) {}
        }
        onFileChanged: reload()
    }
}
