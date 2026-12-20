// Wi-Fi menu: toggle Wi-Fi, list visible networks, connect to saved/open ones,
// or enter a password for a secured network. Opens from the bar's Wi-Fi item.
import QtQuick
import Quickshell
import Quickshell.Networking

DetailPanel {
    id: root

    detailName: "network"

    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var networks: {
        const dev = root.wifiDevice;
        if (!dev)
            return [];
        return dev.networks.values.slice().sort((a, b) =>
            (b.connected - a.connected)
            || ((b.known || false) - (a.known || false))
            || (b.signalStrength - a.signalStrength)
            || a.name.localeCompare(b.name));
    }
    readonly property var connectedNetwork: root.networks.find(n => n.connected) || null

    property string selectedSsid: ""
    property string password: ""

    function signalIcon(strength) {
        return ["\u{f091f}", "\u{f0922}", "\u{f0925}", "\u{f0928}"][Math.min(3, Math.floor((strength || 0) * 4))];
    }

    function activateNetwork(net) {
        if (net.connected) {
            net.disconnect();
            return;
        }
        const open = net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe;
        if (net.known || open) {
            net.connect();
            return;
        }
        root.selectedSsid = root.selectedSsid === net.name ? "" : net.name;
        root.password = "";
    }

    Item {
        width: parent.width
        height: 30

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Wi-Fi"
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
            color: Networking.wifiEnabled ? Theme.base0D : Theme.base02

            Rectangle {
                x: Networking.wifiEnabled ? 22 : 2
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: Theme.base05
            }
            MouseArea {
                anchors.fill: parent
                onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
            }
        }
    }

    Text {
        width: parent.width
        text: !Networking.wifiEnabled
            ? "Wi-Fi is off"
            : root.connectedNetwork
                ? "Connected to " + root.connectedNetwork.name
                : root.wifiDevice ? "Not connected" : "No Wi-Fi adapter"
        color: Theme.base04
        font.family: Theme.font
        font.pixelSize: 12
    }

    ListView {
        visible: Networking.wifiEnabled && root.wifiDevice !== null
        width: parent.width
        height: Math.min(contentHeight, 300)
        clip: true
        spacing: 4
        model: root.networks
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: row
            required property var modelData
            width: ListView.view.width
            height: 38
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
                    text: root.signalIcon(row.modelData.signalStrength)
                    color: row.modelData.connected ? Theme.base0D : Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 15
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 150
                    elide: Text.ElideRight
                    text: row.modelData.name
                    color: row.modelData.connected ? Theme.base0D : Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 13
                    font.bold: row.modelData.connected
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.connected ? "Connected" : row.modelData.known ? "Saved" : ""
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: rowArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.activateNetwork(row.modelData)
            }
        }
    }

    Rectangle {
        visible: root.selectedSsid.length > 0
        width: parent.width
        height: 34
        radius: 6
        color: Theme.base01
        border.width: 1
        border.color: passwordInput.activeFocus ? Theme.base0D : Theme.base02

        TextInput {
            id: passwordInput
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.base05
            selectionColor: Theme.base02
            font.family: Theme.font
            font.pixelSize: 13
            echoMode: TextInput.Password
            focus: root.selectedSsid.length > 0
            onVisibleChanged: if (visible) forceActiveFocus()
            onTextChanged: root.password = text
            Keys.onEscapePressed: {
                root.selectedSsid = "";
                root.password = "";
            }
            Keys.onReturnPressed: {
                const net = root.networks.find(n => n.name === root.selectedSsid);
                if (net) {
                    if (root.password.length > 0)
                        net.connectWithPsk(root.password);
                    else
                        net.connect();
                }
                root.selectedSsid = "";
                root.password = "";
            }
        }

        Text {
            anchors.fill: parent
            anchors.leftMargin: 10
            verticalAlignment: Text.AlignVCenter
            visible: passwordInput.text.length === 0
            text: "Password for " + root.selectedSsid + "…"
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 12
        }
    }
}
