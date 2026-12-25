// Quick settings (SUPER+C): volume and brightness sliders, and tiles for
// Wi-Fi, Bluetooth, microphone, do-not-disturb, night light, keep-awake and
// the power profile. Click a tile to toggle it; right-click Wi-Fi / Bluetooth
// for their TUIs. The bar's status items open their own focused menus.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Networking
import Quickshell.Bluetooth

Scope {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var wifiNet: {
        const dev = Networking.devices.values.find(d => d.type === DeviceType.Wifi);
        return dev ? dev.networks.values.find(n => n.connected) || null : null;
    }
    property real brightness: -1 // -1: no backlight
    property bool nightLight: false
    property string nightLightMode: ""
    property bool nightLightBusy: false

    PwObjectTracker {
        objects: [root.sink, root.source]
    }

    IpcHandler {
        target: "quicksettings"
        function toggle(): void {
            Ui.closeTrayMenu();
            if (!Ui.quickOpen)
                Ui.detail = "";
            Ui.quickOpen = !Ui.quickOpen;
        }
    }

    // Refresh the things we can only poll when the panel opens.
    Connections {
        target: Ui
        function onQuickOpenChanged() {
            if (Ui.quickOpen) {
                brightRead.running = true;
                root.refreshNightLight();
            }
        }
    }
    Process {
        id: brightRead
        command: ["brightnessctl", "-m", "-c", "backlight"]
        stdout: StdioCollector {
            onStreamFinished: {
                const pct = parseInt(text.split(",")[3]);
                root.brightness = isNaN(pct) ? -1 : pct / 100;
            }
        }
    }
    function applyNightLight(raw, code) {
        if (code !== 0) {
            root.nightLight = false;
            root.nightLightMode = "";
            return;
        }
        try {
            const data = JSON.parse(String(raw || "{}"));
            root.nightLight = data.on === true;
            root.nightLightMode = String(data.mode || "");
        } catch (e) {
            root.nightLight = false;
            root.nightLightMode = "";
        }
    }

    function refreshNightLight() {
        if (root.nightLightBusy || nightRead.running)
            return;
        nightRead.running = true;
    }

    function toggleNightLight() {
        if (root.nightLightBusy || nightToggleProc.running)
            return;
        root.nightLightBusy = true;
        root.nightLight = !root.nightLight;
        nightToggleProc.running = false;
        nightToggleProc.command = ["night-light", "toggle"];
        nightToggleProc.running = true;
    }

    Process {
        id: nightRead
        command: ["night-light", "status", "--json"]
        stdout: StdioCollector {
            id: nightReadOut
            waitForEnd: true
        }
        onExited: code => root.applyNightLight(String(nightReadOut.text || ""), code)
    }

    Process {
        id: nightToggleProc
        stdout: StdioCollector {
            id: nightToggleOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.nightLightBusy = false;
            root.applyNightLight(String(nightToggleOut.text || ""), code);
            if (code !== 0)
                root.refreshNightLight();
        }
    }

    function run(cmd) {
        Quickshell.execDetached(cmd);
    }

    // ---- building blocks --------------------------------------------------
    component Slider: Item {
        id: slider
        property string icon
        property real value: 0
        signal moved(real v)
        signal iconClicked
        implicitHeight: 34
        Text {
            id: sIcon
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            text: slider.icon
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 17
            MouseArea {
                anchors.fill: parent
                onClicked: slider.iconClicked()
            }
        }
        Rectangle {
            id: track
            anchors.left: sIcon.right
            anchors.right: sPct.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            height: 8
            radius: 4
            color: Theme.base02
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, slider.value))
                height: parent.height
                radius: 4
                color: Theme.base0D
            }
            Rectangle {
                x: parent.width * Math.max(0, Math.min(1, slider.value)) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: 16
                height: 16
                radius: 8
                color: Theme.base05
                border.width: 2
                border.color: Theme.base0D
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                function set(mx) {
                    slider.moved(Math.max(0, Math.min(1, (mx - 8) / track.width)));
                }
                onPressed: mouse => set(mouse.x)
                onPositionChanged: mouse => set(mouse.x)
            }
        }
        Text {
            id: sPct
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            horizontalAlignment: Text.AlignRight
            text: Math.round(slider.value * 100) + "%"
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 12
        }
    }

    component Tile: Rectangle {
        id: tile
        property string icon
        property string label
        property string sub: ""
        property bool on: false
        signal clicked
        signal rightClicked
        width: 104
        height: 72
        radius: 6
        color: on ? Theme.base0D : tileArea.containsMouse ? Theme.base02 : Theme.base01
        Column {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                text: tile.icon
                color: tile.on ? Theme.base00 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 18
            }
            Text {
                width: tile.width - 20
                elide: Text.ElideRight
                text: tile.label
                color: tile.on ? Theme.base00 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
                font.bold: true
            }
            Text {
                visible: text.length > 0
                width: tile.width - 20
                elide: Text.ElideRight
                text: tile.sub
                color: tile.on ? Theme.base01 : Theme.base04
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.RightButton ? tile.rightClicked() : tile.clicked()
        }
    }

    // ---- the panel --------------------------------------------------------
    PanelWindow {
        id: win
        property real amount: Ui.quickOpen ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 190
                easing.type: Easing.OutCubic
            }
        }
        visible: Ui.quickOpen || amount > 0
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quicksettings"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: if (visible)
            panel.forceActiveFocus()

        MouseArea {
            anchors.fill: parent
            onClicked: Ui.quickOpen = false
        }

        Rectangle {
            id: panel
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 10
            width: 360
            height: col.implicitHeight + 32
            radius: 8
            color: Theme.base00
            border.width: 2
            border.color: Theme.base0D
            opacity: win.amount
            transform: Translate {
                y: (1 - win.amount) * -14
            }
            focus: true
            Keys.onEscapePressed: Ui.quickOpen = false

            MouseArea {
                anchors.fill: parent
            }

            Column {
                id: col
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 16
                }
                spacing: 12

                Slider {
                    width: parent.width
                    visible: root.sink !== null
                    icon: root.sink && root.sink.audio && root.sink.audio.muted ? "\u{f075f}" : "\u{f057e}"
                    value: root.sink && root.sink.audio ? root.sink.audio.volume : 0
                    onMoved: v => {
                        if (root.sink && root.sink.audio) {
                            root.sink.audio.muted = false;
                            root.sink.audio.volume = v;
                        }
                    }
                    onIconClicked: if (root.sink && root.sink.audio)
                        root.sink.audio.muted = !root.sink.audio.muted
                }

                Slider {
                    width: parent.width
                    visible: root.brightness >= 0
                    icon: "\u{f00df}"
                    value: Math.max(0, root.brightness)
                    onMoved: v => {
                        root.brightness = Math.max(0.01, v);
                        root.run(["brightnessctl", "-q", "set", Math.max(1, Math.round(v * 100)) + "%"]);
                    }
                }

                Grid {
                    columns: 3
                    spacing: 8

                    Tile {
                        icon: Networking.wifiEnabled ? "\u{f05a9}" : "\u{f05aa}"
                        label: "Wi-Fi"
                        sub: !Networking.wifiEnabled ? "Off" : root.wifiNet ? root.wifiNet.name : "Not connected"
                        on: Networking.wifiEnabled
                        onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                        onRightClicked: {
                            Ui.quickOpen = false;
                            root.run(["ghostty", "-e", "nmtui"]);
                        }
                    }
                    Tile {
                        readonly property int n: Bluetooth.devices.values.filter(d => d.connected).length
                        icon: root.adapter && root.adapter.enabled ? "\u{f00af}" : "\u{f00b2}"
                        label: "Bluetooth"
                        sub: !root.adapter ? "No adapter" : !root.adapter.enabled ? "Off" : n > 0 ? n + " connected" : "On"
                        on: root.adapter !== null && root.adapter.enabled
                        onClicked: if (root.adapter)
                            root.adapter.enabled = !root.adapter.enabled
                        onRightClicked: {
                            Ui.quickOpen = false;
                            root.run(["ghostty", "-e", "bluetui"]);
                        }
                    }
                    Tile {
                        readonly property bool muted: root.source && root.source.audio ? root.source.audio.muted : true
                        icon: muted ? "\u{f036d}" : "\u{f036c}"
                        label: "Microphone"
                        sub: muted ? "Muted" : "On"
                        on: !muted
                        onClicked: if (root.source && root.source.audio)
                            root.source.audio.muted = !root.source.audio.muted
                    }
                    Tile {
                        icon: NotifState.dnd ? "\u{f009b}" : "\u{f009a}"
                        label: "Quiet"
                        sub: NotifState.dnd ? "Do not disturb" : "Off"
                        on: NotifState.dnd
                        onClicked: NotifState.dnd = !NotifState.dnd
                    }
                    Tile {
                        icon: "\u{f0594}"
                        label: "Night light"
                        sub: root.nightLight
                            ? "On"
                            : (root.nightLightMode === "auto-waiting" ? "Auto" : "Off")
                        on: root.nightLight
                        onClicked: root.toggleNightLight()
                    }
                    Tile {
                        icon: "\u{f0176}"
                        label: "Keep awake"
                        sub: Ui.caffeine ? "No idle lock" : "Off"
                        on: Ui.caffeine
                        onClicked: Ui.caffeine = !Ui.caffeine
                    }
                    Tile {
                        readonly property var names: ["Power saver", "Balanced", "Performance"]
                        icon: PowerProfiles.profile === PowerProfile.Performance ? "\u{f04c5}" : PowerProfiles.profile === PowerProfile.PowerSaver ? "\u{f032a}" : "\u{f0a69}"
                        label: "Power"
                        sub: names[PowerProfiles.profile] || "Balanced"
                        on: PowerProfiles.profile !== PowerProfile.Balanced
                        onClicked: {
                            const order = [PowerProfile.PowerSaver, PowerProfile.Balanced].concat(PowerProfiles.hasPerformanceProfile ? [PowerProfile.Performance] : []);
                            PowerProfiles.profile = order[(order.indexOf(PowerProfiles.profile) + 1) % order.length];
                        }
                    }
                }

                // Footer: screenshot, lock, power menu.
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Repeater {
                        model: [
                            { icon: "\u{f0104}", cmd: ["screenshot"] },
                            { icon: "\u{f033e}", cmd: ["lock-screen"] },
                            { icon: "\u{f0425}", cmd: ["qs", "-c", "main", "ipc", "call", "power", "toggle"] }
                        ]
                        Rectangle {
                            required property var modelData
                            width: 36
                            height: 36
                            radius: 18
                            color: fArea.containsMouse ? Theme.base02 : Theme.base01
                            Text {
                                anchors.centerIn: parent
                                text: modelData.icon
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 16
                            }
                            MouseArea {
                                id: fArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    Ui.quickOpen = false;
                                    root.run(modelData.cmd);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
