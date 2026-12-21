// Top bar, one per screen.
//   left:   workspaces (live via Quickshell.Hyprland; click to switch) and
//           the focused window's title
//   centre: clock (click for the calendar)
//   right:  now playing (click play/pause, right-click next), tray, volume
//           (click: audio menu, right-click: mute, scroll adjusts), network
//           (click: Wi-Fi menu, right-click: nmtui), bluetooth (click:
//           Bluetooth menu, right-click: bluetui), AirPods (shown while
//           connected, click: battery and listening modes, right-click:
//           cycle mode), Tailscale (click: Tailscale menu, right-click:
//           toggle), battery (click: battery
//           menu, laptops only), notifications bell (click: centre,
//           right-click: do not disturb), power menu
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Wayland

Scope {
    id: root

    readonly property string focusedTitle: Hyprland.activeToplevel ? Hyprland.activeToplevel.title : ""

    readonly property var sink: Pipewire.defaultAudioSink
    // The player to show: whichever is playing, else the first one.
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) || Mpris.players.values[0] || null

    PwObjectTracker {
        objects: [root.sink]
    }

    // Screen recording indicator: polls for wf-recorder (started by
    // `screenrec`), so it's right even if the shell restarts mid-recording.
    property bool recording: false
    Process {
        id: recCheck
        command: ["pgrep", "-x", "wf-recorder"]
        onExited: code => root.recording = code === 0
    }
    Timer {
        interval: 1500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: recCheck.running = true
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // ---- small helpers ----------------------------------------------------
    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    component Glyph: Text {
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 15
        verticalAlignment: Text.AlignVCenter
    }
    component Label: Text {
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
    }
    // A clickable bar item with a hover highlight.
    component Chip: Rectangle {
        id: chip
        property alias hovered: area.containsMouse
        default property alias content: row.data
        signal clicked(var mouse)
        signal scrolled(var wheel)
        implicitWidth: row.implicitWidth + 14
        implicitHeight: 22
        radius: 4
        color: hovered ? Theme.base01 : "transparent"
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: mouse => chip.clicked(mouse)
            onWheel: wheel => chip.scrolled(wheel)
        }
    }

    function run(cmd) {
        Quickshell.execDetached(cmd);
    }

    function volumeIcon() {
        if (!root.sink || !root.sink.audio)
            return "\u{f075f}";
        const v = root.sink.audio.volume;
        if (root.sink.audio.muted || v === 0)
            return "\u{f075f}";
        return v < 0.34 ? "\u{f057f}" : v < 0.67 ? "\u{f0580}" : "\u{f057e}";
    }

    function batteryIcon(frac, charging) {
        if (charging)
            return "\u{f0084}";
        const icons = ["\u{f008e}", "\u{f007a}", "\u{f007b}", "\u{f007c}", "\u{f007d}", "\u{f007e}", "\u{f007f}", "\u{f0080}", "\u{f0081}", "\u{f0082}", "\u{f0079}"];
        return icons[Math.max(0, Math.min(10, Math.round(frac * 10)))];
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: bar
            required property var modelData
            screen: modelData

            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: 34
            color: "transparent"
            WlrLayershell.namespace: "dotfiles-bar"

            // Hyprland blurs the backdrop; tint only the glass, not its contents.
            Rectangle {
                anchors.fill: parent
                color: root.tint(Theme.base00, 0.68)

                Rectangle {
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                    height: 1
                    color: root.tint(Theme.base05, 0.18)
                }
            }

            // "Keep awake" (quick settings): no idle lock / screen off while on.
            IdleInhibitor {
                window: bar
                enabled: Ui.caffeine
            }

            // ---- left: NixOS menu, tags + title --------------------------
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Chip {
                    id: nixosLogo
                    color: Ui.detail === "nixos" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    Glyph {
                        text: "\u{f313}"
                        font.pixelSize: 16
                        color: Ui.detail === "nixos" ? Theme.base0D : Theme.base05
                    }
                    onClicked: Ui.toggleDetail("nixos")
                }

                Repeater {
                    model: 9

                    Rectangle {
                        required property int index
                        readonly property int wsId: index + 1
                        readonly property var ws: Hyprland.workspaces.values.find(w => w.id === wsId)
                        readonly property bool active: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id === wsId : false
                        readonly property bool urgent: ws ? ws.urgent : false
                        readonly property bool occupied: ws !== undefined
                        width: 24
                        height: 20
                        radius: 4
                        color: active ? Theme.base0D : urgent ? Theme.base08 : tagArea.containsMouse ? Theme.base01 : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: wsId
                            font.family: Theme.font
                            font.pixelSize: 12
                            font.bold: active
                            color: active || urgent ? Theme.base00 : occupied ? Theme.base05 : Theme.base03
                        }
                        // occupied marker
                        Rectangle {
                            visible: occupied && !active
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 10
                            height: 2
                            radius: 1
                            color: Theme.base0D
                        }
                        MouseArea {
                            id: tagArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: Hyprland.dispatch('hl.dsp.focus({ workspace = "' + wsId + '" })')
                        }
                    }
                }

                Item {
                    width: 8
                    height: 1
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.min(280, bar.width / 4))
                    elide: Text.ElideRight
                    color: Theme.base04
                    text: root.focusedTitle
                }
            }

            // ---- centre: clock (click for the calendar) ------------------
            Chip {
                anchors.centerIn: parent
                color: Ui.calendarOpen ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                Label {
                    font.bold: true
                    text: Qt.formatDateTime(clock.date, "ddd MMM d  h:mm AP")
                }
                onClicked: {
                    Ui.closeTrayMenu();
                    Ui.detail = "";
                    Ui.quickOpen = false;
                    Ui.calendarOpen = !Ui.calendarOpen;
                }
            }

            // ---- right: status -------------------------------------------
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                // Recording indicator: click stops it.
                Chip {
                    visible: root.recording
                    color: hovered ? Theme.base02 : Theme.base01
                    Glyph {
                        text: "\u{f044a}"
                        color: Theme.base08
                        SequentialAnimation on opacity {
                            running: root.recording
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.3; duration: 700 }
                            NumberAnimation { to: 1; duration: 700 }
                        }
                    }
                    Label {
                        text: "REC"
                        color: Theme.base08
                        font.bold: true
                    }
                    onClicked: root.run(["screenrec"])
                }

                // Now playing
                Chip {
                    id: media
                    visible: root.player !== null && root.player.trackTitle !== ""
                    Glyph {
                        text: root.player && root.player.isPlaying ? "\u{f03e4}" : "\u{f040a}"
                        color: Theme.base0B
                    }
                    Label {
                        width: Math.min(implicitWidth, 260)
                        elide: Text.ElideRight
                        text: root.player ? root.player.trackTitle + (root.player.trackArtist ? "  ·  " + root.player.trackArtist : "") : ""
                    }
                    onClicked: mouse => {
                        if (!root.player)
                            return;
                        if (mouse.button === Qt.RightButton && root.player.canGoNext)
                            root.player.next();
                        else if (root.player.canTogglePlaying)
                            root.player.togglePlaying();
                    }
                }

                // System tray: left click activates, middle click secondary
                // activates, right click opens its DBus menu; menu-only
                // items open their menu on left click too.
                Repeater {
                    model: SystemTray.items
                    Chip {
                        id: trayChip
                        required property var modelData
                        Image {
                            id: trayIcon
                            width: 16
                            height: 16
                            sourceSize.width: 16
                            sourceSize.height: 16
                            smooth: true
                            source: trayChip.modelData.icon
                        }
                        Glyph {
                            visible: trayIcon.status === Image.Error
                            text: "\u{f108}"
                            font.pixelSize: 13
                        }
                        onClicked: mouse => {
                            if (mouse.button === Qt.MiddleButton) {
                                trayChip.modelData.secondaryActivate();
                            } else if (mouse.button === Qt.RightButton || trayChip.modelData.onlyMenu) {
                                if (trayChip.modelData.hasMenu && trayChip.modelData.menu) {
                                    const p = trayChip.mapToItem(null, 0, 0);
                                    Ui.openTrayMenu(
                                        trayChip.modelData,
                                        bar.screen,
                                        p.x + trayChip.width,
                                        bar.height + 4
                                    );
                                } else if (mouse.button === Qt.LeftButton) {
                                    trayChip.modelData.activate();
                                }
                            } else {
                                trayChip.modelData.activate();
                            }
                        }
                    }
                }

                // Volume
                Chip {
                    visible: root.sink !== null
                    color: Ui.detail === "audio" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    Glyph {
                        text: root.volumeIcon()
                        color: root.sink && root.sink.audio && root.sink.audio.muted ? Theme.base03 : Theme.base05
                    }
                    Label {
                        text: root.sink && root.sink.audio ? Math.round(root.sink.audio.volume * 100) + "%" : ""
                    }
                    onClicked: mouse => {
                        if (!root.sink || !root.sink.audio)
                            return;
                        if (mouse.button === Qt.RightButton)
                            root.sink.audio.muted = !root.sink.audio.muted;
                        else
                            Ui.toggleDetail("audio");
                    }
                    onScrolled: wheel => {
                        if (!root.sink || !root.sink.audio)
                            return;
                        const v = root.sink.audio.volume + (wheel.angleDelta.y > 0 ? 0.05 : -0.05);
                        root.sink.audio.volume = Math.max(0, Math.min(1, v));
                    }
                }

                // Network: wired or the connected Wi-Fi's strength.
                Chip {
                    id: net
                    color: Ui.detail === "network" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    readonly property var device: Networking.devices.values.find(d => d.connected) || null
                    readonly property var wifi: device && device.type === DeviceType.Wifi ? device.networks.values.find(n => n.connected) || null : null
                    Glyph {
                        text: !net.device ? "\u{f092e}" : net.device.type === DeviceType.Wired ? "\u{f0200}" : !net.wifi ? "\u{f092f}" : ["\u{f091f}", "\u{f0922}", "\u{f0925}", "\u{f0928}"][Math.min(3, Math.floor(net.wifi.signalStrength * 4))]
                        color: net.device ? Theme.base05 : Theme.base03
                    }
                    onClicked: mouse => mouse.button === Qt.RightButton ? root.run(["ghostty", "-e", "nmtui"]) : Ui.toggleDetail("network")
                }

                // Bluetooth: shown when there's an adapter.
                Chip {
                    id: bt
                    visible: Bluetooth.defaultAdapter !== null
                    color: Ui.detail === "bluetooth" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    readonly property int connected: Bluetooth.devices.values.filter(d => d.connected).length
                    Glyph {
                        text: !Bluetooth.defaultAdapter || !Bluetooth.defaultAdapter.enabled ? "\u{f00b2}" : bt.connected > 0 ? "\u{f00b1}" : "\u{f00af}"
                        color: Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled ? Theme.base05 : Theme.base03
                    }
                    Label {
                        visible: bt.connected > 0
                        text: bt.connected
                    }
                    onClicked: mouse => mouse.button === Qt.RightButton ? root.run(["ghostty", "-e", "bluetui"]) : Ui.toggleDetail("bluetooth")
                }

                // AirPods: shown only while connected or reporting battery nearby.
                Chip {
                    id: podsChip
                    visible: PodsState.available
                    color: Ui.detail === "pods" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    PodsIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 15
                        color: PodsState.lowBattery ? Theme.base08
                            : PodsState.hasAirPods ? Theme.base05 : Theme.base03
                        variant: PodsState.variant
                    }
                    Label {
                        visible: PodsState.lowestLevel >= 0
                        text: PodsState.lowestLevel + "%"
                        color: PodsState.lowBattery ? Theme.base08 : Theme.base05
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            PodsState.cycleNoiseMode();
                        else
                            Ui.toggleDetail("pods");
                    }
                }

                // Tailscale: 3x3 dot mark, dimmed/crossed when off.
                Chip {
                    id: tailscale
                    visible: TailscaleState.installed
                    color: Ui.detail === "tailscale" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    TailscaleIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 15
                        color: TailscaleState.isActive ? Theme.base05 : Theme.base03
                        crossed: !TailscaleState.isActive
                        warning: TailscaleState.needsLogin
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            TailscaleState.toggle();
                        else
                            Ui.toggleDetail("tailscale");
                    }
                }

                // Battery: laptops only.
                Chip {
                    id: battery
                    color: Ui.detail === "battery" ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    readonly property var dev: UPower.displayDevice
                    readonly property real frac: dev ? (dev.percentage > 1 ? dev.percentage / 100 : dev.percentage) : 0
                    readonly property bool charging: dev && dev.state === UPowerDeviceState.Charging
                    visible: dev !== null && dev.isLaptopBattery
                    Glyph {
                        text: root.batteryIcon(battery.frac, battery.charging)
                        color: battery.frac < 0.15 && !battery.charging ? Theme.base08 : Theme.base05
                    }
                    Label {
                        text: Math.round(battery.frac * 100) + "%"
                    }
                    onClicked: Ui.toggleDetail("battery")
                }

                // Notifications: bell (struck through with do-not-disturb on)
                // and the unread count.
                Chip {
                    Glyph {
                        text: NotifState.dnd ? "\u{f009b}" : "\u{f009a}"
                        color: NotifState.dnd ? Theme.base03 : NotifState.unread > 0 ? Theme.base0A : Theme.base05
                    }
                    Label {
                        visible: NotifState.unread > 0
                        text: NotifState.unread
                        color: Theme.base0A
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            NotifState.dnd = !NotifState.dnd;
                        else
                            NotifState.centerOpen = !NotifState.centerOpen;
                    }
                }

                // Power menu
                Chip {
                    Glyph {
                        text: "\u{f0425}"
                        color: Theme.base08
                    }
                    onClicked: root.run(["qs", "-c", "main", "ipc", "call", "power", "toggle"])
                }
            }
        }
    }
}
