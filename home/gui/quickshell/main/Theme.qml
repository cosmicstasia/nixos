// Active theme's base16 palette, used across the shell as Theme.base00 etc.
// The palette is written to ~/.config/quickshell/theme.json by `theme`.
// Colours cross-fade smoothly whenever the theme switches.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string font: "JetBrainsMono Nerd Font"

    property var palette: ({
        base00: "#1a1b26",
        base01: "#272936",
        base02: "#353746",
        base03: "#5a5f78",
        base04: "#7d83a2",
        base05: "#a9b1d6",
        base06: "#acb0d0",
        base07: "#acb0d0",
        base08: "#f7768e",
        base09: "#e0af68",
        base0A: "#e0af68",
        base0B: "#9ece6a",
        base0C: "#449dab",
        base0D: "#7aa2f7",
        base0E: "#ad8ee6",
        base0F: "#ff7a93"
    })

    property color base00: palette.base00 || "#1a1b26"
    property color base01: palette.base01 || "#272936"
    property color base02: palette.base02 || "#353746"
    property color base03: palette.base03 || "#5a5f78"
    property color base04: palette.base04 || "#7d83a2"
    property color base05: palette.base05 || "#a9b1d6"
    property color base06: palette.base06 || "#acb0d0"
    property color base07: palette.base07 || "#acb0d0"
    property color base08: palette.base08 || "#f7768e"
    property color base09: palette.base09 || "#e0af68"
    property color base0A: palette.base0A || "#e0af68"
    property color base0B: palette.base0B || "#9ece6a"
    property color base0C: palette.base0C || "#449dab"
    property color base0D: palette.base0D || "#7aa2f7"
    property color base0E: palette.base0E || "#ad8ee6"
    property color base0F: palette.base0F || "#ff7a93"

    Behavior on base00 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base01 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base02 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base03 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base04 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base05 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base06 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base07 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base08 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base09 { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base0A { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base0B { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base0C { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base0D { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base0E { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on base0F { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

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
