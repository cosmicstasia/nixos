// Bluetooth menu: toggle the adapter, scan, and connect/disconnect/pair
// devices. Opens from the bar's Bluetooth item.
import QtQuick
import Quickshell
import Quickshell.Bluetooth

DetailPanel {
    id: root

    detailName: "bluetooth"

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var devices: {
        if (!root.adapter)
            return [];
        return Bluetooth.devices.values.filter(d => d.name || d.deviceName || d.address).slice().sort((a, b) =>
            (b.connected - a.connected)
            || (b.paired - a.paired)
            || (b.bonded - a.bonded)
            || (a.name || a.deviceName || a.address).localeCompare(b.name || b.deviceName || b.address));
    }

    function deviceName(d) {
        return d.name || d.deviceName || d.address;
    }

    function deviceSub(d) {
        if (d.connected)
            return d.batteryAvailable ? "Connected · " + Math.round(d.battery * 100) + "%" : "Connected";
        if (d.state === BluetoothDeviceState.Connecting)
            return "Connecting…";
        if (d.state === BluetoothDeviceState.Disconnecting)
            return "Disconnecting…";
        if (d.pairing)
            return "Pairing…";
        if (d.paired || d.bonded)
            return "Paired";
        return "Click to pair";
    }

    function activateDevice(d) {
        if (d.connected)
            d.disconnect();
        else if (d.paired || d.bonded)
            d.connect();
        else
            d.pair();
    }

    Item {
        width: parent.width
        height: 30

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Bluetooth"
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 15
            font.bold: true
        }

        Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 42
            height: 22
            radius: 11
            color: root.adapter && root.adapter.enabled ? Theme.base0D : Theme.base02

            Rectangle {
                x: root.adapter && root.adapter.enabled ? 22 : 2
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: Theme.base05
            }
            MouseArea {
                anchors.fill: parent
                onClicked: if (root.adapter)
                    root.adapter.enabled = !root.adapter.enabled
            }
        }
    }

    Item {
        width: parent.width
        height: 28
        visible: root.adapter !== null

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: !root.adapter ? "No adapter"
                : !root.adapter.enabled ? "Bluetooth is off"
                : root.adapter.discovering ? "Scanning…" : "Nearby devices"
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 12
        }

        Rectangle {
            visible: root.adapter && root.adapter.enabled
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 72
            height: 24
            radius: 5
            color: scanArea.containsMouse ? Theme.base02 : Theme.base01

            Text {
                anchors.centerIn: parent
                text: root.adapter && root.adapter.discovering ? "Stop" : "Scan"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }
            MouseArea {
                id: scanArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: if (root.adapter)
                    root.adapter.discovering = !root.adapter.discovering
            }
        }
    }

    Text {
        visible: root.adapter === null
        width: parent.width
        text: "No Bluetooth adapter found"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 12
    }

    ListView {
        visible: root.adapter !== null && root.adapter.enabled
        width: parent.width
        height: Math.min(contentHeight, 300)
        clip: true
        spacing: 4
        model: root.devices
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: row
            required property var modelData
            width: ListView.view.width
            height: 40
            radius: 6
            color: rowArea.containsMouse ? Theme.base01 : "transparent"

            Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.connected ? "\u{f00b1}" : "\u{f00af}"
                    color: row.modelData.connected ? Theme.base0D : Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 15
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 40
                    spacing: 1

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.deviceName(row.modelData)
                        color: row.modelData.connected ? Theme.base0D : Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 13
                        font.bold: row.modelData.connected
                    }
                    Text {
                        text: root.deviceSub(row.modelData)
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }
            }

            MouseArea {
                id: rowArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.activateDevice(row.modelData)
            }
        }
    }
}
