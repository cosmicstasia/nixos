//@ pragma IconTheme Papirus-Dark
// Quickshell desktop shell (config "main", started by systemd). Each piece
// lives in its own file next to this one:
//   Bar           NixOS menu, workspaces, window title, clock (+ Calendar),
//                 tray, volume, network, bluetooth, AirPods, Tailscale,
//                 battery, notifications, power, weather and indicator strip
//   QuickSettings sliders + toggles (SUPER+C)
//   NetworkMenu / BluetoothMenu / PodsMenu / BatteryMenu / ScreenTimeMenu /
//   AudioMenu / TailscaleMenu focused popup menus for each bar status item
//   Launcher      apps (SUPER+Space), theme picker (SUPER+Ctrl+T), plus
//                 clipboard history as a launcher command
//   Clipboard     clipboard history overlay (SUPER+Shift+V)
//   Notifications popups, top right; history in NotificationCenter (SUPER+N)
//   Osd           volume / brightness
//   PolkitDialog  admin password prompts
//   PowerMenu     lock / suspend / log out / reboot / shut down
//   Cheatsheet    keybinds (SUPER+/)
//   Welcome       first-login card with the essential keys (once)
//   BatteryWatch  low-battery notifications (15%, critical at 5%)
// Colours come from Theme.qml (the active theme's base16 palette):
// base00 = background, base05 = text, base0D = accent, base08 = alert...
import Quickshell
import QtQuick
import Quickshell.Io
import "services"
// Only plugins use these, and they load by address: Quickshell needs to see the
// folder imported once to serve it to them.
import "Ui" as PluginParts

ShellRoot {
    id: shellRoot

    // Runtime handshake for the restart cover: the new shell touches this
    // shortly after it has mapped its windows, and the short-lived cover
    // config fades out. The helper removes any stale file before starting
    // the cover.
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string readyPath: runtimeDir + "/quickshell-main.ready"

    Timer {
        interval: 300
        running: true
        repeat: false
        onTriggered: Quickshell.execDetached(["touch", shellRoot.readyPath])
    }

    PluginHost {}
    Bar {}
    NixosMenu {}
    Calendar {}
    QuickSettings {}
    NetworkMenu {}
    BluetoothMenu {}
    PodsMenu {}
    BatteryMenu {}
    ScreenTimeMenu {}
    AudioMenu {}
    TailscaleMenu {}
    MediaMenu {}
    TrayMenu {}
    TrayManageMenu {}
    Launcher {}
    Notifications {}
    NotificationCenter {}
    Osd {}
    PolkitDialog {}
    PowerMenu {}
    Cheatsheet {}
    Welcome {}
    BatteryWatch {}
}
