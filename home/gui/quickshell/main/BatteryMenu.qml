// Battery details: percentage, charging state, time estimate, health and
// capacity. Opens from the bar's battery item.
import QtQuick
import Quickshell
import Quickshell.Services.UPower

DetailPanel {
    id: root

    detailName: "battery"

    readonly property var dev: UPower.displayDevice
    readonly property real frac: dev ? (dev.percentage > 1 ? dev.percentage / 100 : dev.percentage) : 0
    readonly property bool charging: dev && dev.state === UPowerDeviceState.Charging
    readonly property bool full: dev && dev.state === UPowerDeviceState.FullyCharged

    function stateText() {
        if (!root.dev)
            return "No battery";
        switch (root.dev.state) {
        case UPowerDeviceState.Charging:
            return "Charging";
        case UPowerDeviceState.Discharging:
            return "On battery";
        case UPowerDeviceState.FullyCharged:
            return "Fully charged";
        case UPowerDeviceState.PendingCharge:
            return "Pending charge";
        case UPowerDeviceState.PendingDischarge:
            return "Pending discharge";
        default:
            return "Unknown";
        }
    }

    function duration(seconds) {
        if (!seconds || seconds <= 0 || !isFinite(seconds))
            return "";
        const mins = Math.round(seconds / 60);
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        return h > 0 ? h + "h " + m + "m" : m + "m";
    }

    function batteryIcon() {
        if (!root.dev)
            return "\u{f008e}";
        if (root.charging)
            return "\u{f0084}";
        const icons = ["\u{f008e}", "\u{f007a}", "\u{f007b}", "\u{f007c}", "\u{f007d}", "\u{f007e}", "\u{f007f}", "\u{f0080}", "\u{f0081}", "\u{f0082}", "\u{f0079}"];
        return icons[Math.max(0, Math.min(10, Math.round(root.frac * 10)))];
    }

    Text {
        text: "Battery"
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 15
        font.bold: true
    }

    Text {
        visible: root.dev === null
        text: "No battery found"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 12
    }

    Column {
        visible: root.dev !== null
        width: parent.width
        spacing: 10

        Row {
            width: parent.width
            spacing: 14

            Text {
                text: root.batteryIcon()
                color: root.frac < 0.15 && !root.charging ? Theme.base08 : Theme.base0D
                font.family: Theme.font
                font.pixelSize: 42
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    text: Math.round(root.frac * 100) + "%"
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 26
                    font.bold: true
                }
                Text {
                    text: root.stateText()
                    color: root.charging ? Theme.base0B : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 8
            radius: 4
            color: Theme.base02

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, root.frac))
                height: parent.height
                radius: 4
                color: root.frac < 0.15 && !root.charging ? Theme.base08 : root.charging ? Theme.base0B : Theme.base0D
            }
        }

        Text {
            readonly property string t: root.charging ? root.duration(root.dev.timeToFull) : root.duration(root.dev.timeToEmpty)
            visible: t.length > 0
            text: root.charging ? t + " until full" : t + " remaining"
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 12
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.base02
        }

        Grid {
            columns: 2
            columnSpacing: 16
            rowSpacing: 6
            width: parent.width

            Text {
                text: "Health"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 12
            }
            Text {
                text: root.dev && root.dev.healthSupported ? Math.round(root.dev.healthPercentage) + "%" : "Unknown"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
            }

            Text {
                text: "Capacity"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 12
            }
            Text {
                text: root.dev ? Number(root.dev.energy).toFixed(1) + " / " + Number(root.dev.energyCapacity).toFixed(1) + " Wh" : ""
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
            }

            Text {
                visible: root.dev && root.dev.model.length > 0
                text: "Model"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 12
            }
            Text {
                visible: root.dev && root.dev.model.length > 0
                text: root.dev ? root.dev.model : ""
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
            }
        }
    }
}
