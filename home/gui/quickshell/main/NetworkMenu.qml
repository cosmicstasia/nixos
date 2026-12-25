// Wi-Fi menu: connection summary (SSID, security, signal, IP), Wi-Fi toggle,
// live scanned network list with signal strength and security labels, inline
// password form for secured networks, and right-click to forget saved ones.
// Opens from the bar's network item; right-click the bar item for nmtui.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "services"

DetailPanel {
    id: root

    detailName: "network"
    panelWidth: 390

    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var networks: {
        const dev = root.wifiDevice;
        if (!dev)
            return [];
        return dev.networks.values
            .filter(n => n.name && n.name.length > 0)
            .slice()
            .sort((a, b) =>
                (b.connected - a.connected)
                || ((b.known || false) - (a.known || false))
                || (b.signalStrength - a.signalStrength)
                || a.name.localeCompare(b.name));
    }
    readonly property var connectedNetwork: root.networks.find(n => n.connected) || null
    readonly property var selectedNetwork: root.networks.find(n => n.name === root.selectedSsid) || null

    property string selectedSsid: ""
    property string password: ""
    property bool showPassword: false
    property string pendingSsid: ""
    property var pendingNetwork: null
    property string errorText: ""
    property string ipAddress: ""

    onSelectedSsidChanged: {
        if (selectedSsid.length > 0)
            Qt.callLater(() => passwordInput.forceActiveFocus());
    }

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function signalIcon(strength) {
        const s = strength || 0;
        if (s >= 0.8)
            return "\u{f0928}";
        if (s >= 0.6)
            return "\u{f0925}";
        if (s >= 0.35)
            return "\u{f0922}";
        return "\u{f091f}";
    }

    function signalQuality(strength) {
        const s = strength || 0;
        if (s >= 0.8)
            return "Excellent";
        if (s >= 0.6)
            return "Good";
        if (s >= 0.35)
            return "Fair";
        return "Weak";
    }

    function securityLabel(type) {
        switch (type) {
        case WifiSecurityType.Open:
            return "Open";
        case WifiSecurityType.Owe:
            return "OWE";
        case WifiSecurityType.Wpa3SuiteB192:
        case WifiSecurityType.Sae:
            return "WPA3";
        case WifiSecurityType.Wpa2Eap:
            return "WPA2 Enterprise";
        case WifiSecurityType.Wpa2Psk:
            return "WPA2";
        case WifiSecurityType.WpaEap:
            return "WPA Enterprise";
        case WifiSecurityType.WpaPsk:
            return "WPA";
        case WifiSecurityType.StaticWep:
        case WifiSecurityType.DynamicWep:
        case WifiSecurityType.Leap:
            return "WEP";
        default:
            return "Secured";
        }
    }

    function parseIps(raw) {
        let data;
        try {
            data = JSON.parse(raw);
        } catch (e) {
            root.ipAddress = "";
            return;
        }
        const devName = root.wifiDevice ? root.wifiDevice.name : "";
        let fallback = "";
        if (Array.isArray(data)) {
            for (const entry of data) {
                const addr = entry.addr_info ? entry.addr_info.find(a => a.family === "inet") : null;
                if (!addr || !addr.local)
                    continue;
                if (!fallback)
                    fallback = addr.local;
                if (entry.ifname === devName) {
                    root.ipAddress = addr.local;
                    return;
                }
            }
        }
        root.ipAddress = fallback;
    }

    function refreshScan() {
        if (!root.wifiDevice || !Networking.wifiEnabled)
            return;
        root.wifiDevice.scannerEnabled = false;
        scanRestart.restart();
        ipProc.running = true;
    }

    function toggleWifi() {
        if (!root.wifiDevice)
            return;
        Networking.wifiEnabled = !Networking.wifiEnabled;
        root.errorText = "";
        if (!Networking.wifiEnabled) {
            root.selectedSsid = "";
            root.password = "";
            root.showPassword = false;
        }
    }

    function activateNetwork(net) {
        if (!net || net.connected)
            return;
        root.errorText = "";
        const open = net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe;
        if (net.known || open) {
            root.pendingSsid = net.name;
            root.pendingNetwork = net;
            pendingTimeout.restart();
            net.connect();
            return;
        }
        root.selectedSsid = net.name;
        root.password = "";
        root.showPassword = false;
    }

    function connectSelected() {
        const net = root.selectedNetwork;
        if (!net || root.password.length === 0)
            return;
        root.errorText = "";
        root.pendingSsid = net.name;
        root.pendingNetwork = net;
        pendingTimeout.restart();
        net.connectWithPsk(root.password);
        root.selectedSsid = "";
        root.password = "";
        root.showPassword = false;
    }

    Timer {
        id: scanRestart
        interval: 140
        repeat: false
        onTriggered: {
            if (root.wifiDevice && Networking.wifiEnabled && Ui.detail === "network")
                root.wifiDevice.scannerEnabled = true;
            ipProc.running = true;
        }
    }

    Timer {
        id: pendingTimeout
        interval: 20000
        repeat: false
        onTriggered: {
            if (root.pendingSsid.length > 0) {
                root.errorText = "Timed out connecting to " + root.pendingSsid + ".";
                root.pendingSsid = "";
                root.pendingNetwork = null;
            }
        }
    }

    Process {
        id: ipProc
        command: ["ip", "-j", "-4", "addr", "show", "scope", "global"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.parseIps(text)
        }
    }

    Connections {
        target: Ui
        function onDetailChanged() {
            const open = Ui.detail === "network";
            if (root.wifiDevice)
                root.wifiDevice.scannerEnabled = open && Networking.wifiEnabled;
            if (open) {
                root.errorText = "";
                scanRestart.restart();
                ipProc.running = true;
            } else {
                root.selectedSsid = "";
                root.password = "";
                root.showPassword = false;
            }
        }
    }

    Connections {
        target: Networking
        function onWifiEnabledChanged() {
            if (root.wifiDevice)
                root.wifiDevice.scannerEnabled = Networking.wifiEnabled && Ui.detail === "network";
            if (Networking.wifiEnabled && Ui.detail === "network")
                scanRestart.restart();
            else {
                root.selectedSsid = "";
                root.password = "";
                root.pendingSsid = "";
                root.pendingNetwork = null;
            }
        }
    }

    Connections {
        target: root.pendingNetwork
        function onConnectionFailed(reason) {
            root.errorText = "Could not connect to " + root.pendingSsid + " — check the password.";
            root.pendingSsid = "";
            root.pendingNetwork = null;
            pendingTimeout.stop();
        }
        function onConnectedChanged() {
            if (root.pendingNetwork && root.pendingNetwork.connected) {
                root.pendingSsid = "";
                root.pendingNetwork = null;
                root.errorText = "";
                pendingTimeout.stop();
                ipProc.running = true;
            }
        }
    }

    Connections {
        target: root.wifiDevice
        function onConnectedChanged() {
            if (Ui.detail === "network")
                ipProc.running = true;
        }
    }

    // ---- header ----------------------------------------------------------
    Row {
        width: parent.width
        spacing: 10

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Networking.wifiEnabled && root.connectedNetwork ? "\u{f05a9}" : "\u{f05aa}"
            color: !root.wifiDevice || !Networking.wifiEnabled ? Theme.base03 : root.connectedNetwork ? Theme.base0D : Theme.base05
            font.family: Theme.font
            font.pixelSize: 22
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            // Icon + refresh + toggle + three gaps.
            width: parent.width - 120
            spacing: 1

            Text {
                text: "Wi-Fi"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: !root.wifiDevice
                    ? "No Wi-Fi adapter"
                    : !Networking.wifiEnabled
                        ? "Wi-Fi is off"
                        : root.connectedNetwork
                            ? "Connected to " + root.connectedNetwork.name
                            : "Not connected"
                color: root.connectedNetwork && Networking.wifiEnabled ? Theme.base0B : Theme.base04
                font.family: Theme.font
                font.pixelSize: 12
            }
        }

        Rectangle {
            width: 26
            height: 26
            radius: 13
            opacity: root.wifiDevice && Networking.wifiEnabled ? 1 : 0.4
            color: refreshArea.containsMouse ? Theme.base02 : Theme.base01

            Text {
                anchors.centerIn: parent
                text: "\u{f021}"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 13
            }
            MouseArea {
                id: refreshArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: root.wifiDevice !== null && Networking.wifiEnabled
                onClicked: root.refreshScan()
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 42
            height: 22
            radius: 11
            opacity: root.wifiDevice ? 1 : 0.45
            color: Networking.wifiEnabled ? Theme.base0D : Theme.base02
            Behavior on color { ColorAnimation { duration: 160 } }

            Rectangle {
                x: Networking.wifiEnabled ? 22 : 2
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: Theme.base05
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
            MouseArea {
                anchors.fill: parent
                enabled: root.wifiDevice !== null
                onClicked: root.toggleWifi()
            }
        }
    }

    Text {
        visible: root.errorText.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.errorText
        color: Theme.base08
        font.family: Theme.font
        font.pixelSize: 11
    }

    // ---- connected network card ------------------------------------------
    Rectangle {
        visible: Networking.wifiEnabled && root.connectedNetwork !== null
        width: parent.width
        height: connectedColumn.implicitHeight + 20
        radius: 8
        color: Theme.base01
        border.width: 1
        border.color: root.tint(Theme.base0D, 0.45)

        Column {
            id: connectedColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 6

            Row {
                width: parent.width
                spacing: 10

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.connectedNetwork ? root.signalIcon(root.connectedNetwork.signalStrength) : ""
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 22
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 40
                    spacing: 1

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.connectedNetwork ? root.connectedNetwork.name : ""
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.connectedNetwork
                            ? "Connected · " + root.securityLabel(root.connectedNetwork.security)
                                + " · " + Math.round(root.connectedNetwork.signalStrength * 100) + "% ("
                                + root.signalQuality(root.connectedNetwork.signalStrength) + ")"
                            : ""
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }
            }

            Text {
                visible: root.ipAddress.length > 0
                text: "IP address  " + root.ipAddress
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }

            Row {
                spacing: 8

                Rectangle {
                    width: 98
                    height: 26
                    radius: 5
                    color: disconnectArea.containsMouse ? Theme.base02 : Theme.base00
                    border.width: 1
                    border.color: Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Disconnect"
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: disconnectArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: if (root.connectedNetwork)
                            root.connectedNetwork.disconnect()
                    }
                }

                Rectangle {
                    visible: root.connectedNetwork !== null && root.connectedNetwork.known
                    width: 76
                    height: 26
                    radius: 5
                    color: forgetArea.containsMouse ? Theme.base02 : Theme.base00
                    border.width: 1
                    border.color: Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Forget"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: forgetArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: if (root.connectedNetwork)
                            root.connectedNetwork.forget()
                    }
                }

                Rectangle {
                    visible: root.connectedNetwork !== null
                    width: 66
                    height: 26
                    radius: 5
                    color: shareArea.containsMouse ? Theme.base02 : Theme.base00
                    border.width: 1
                    border.color: root.tint(Theme.base0D, 0.55)

                    Text {
                        anchors.centerIn: parent
                        text: "Share"
                        color: Theme.base0D
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: shareArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            Ui.detail = "";
                            PluginRegistry.open("wifi-qr", JSON.stringify({
                                iface: root.wifiDevice ? root.wifiDevice.name : "",
                                ssid: root.connectedNetwork ? root.connectedNetwork.name : ""
                            }));
                        }
                    }
                }
            }
        }
    }

    // ---- password form ---------------------------------------------------
    Rectangle {
        visible: root.selectedSsid.length > 0
        width: parent.width
        height: formColumn.implicitHeight + 20
        radius: 8
        color: Theme.base01
        border.width: 1
        border.color: root.tint(Theme.base0D, 0.45)

        Column {
            id: formColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 8

            Row {
                width: parent.width
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u{f033e}"
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 16
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 34
                    spacing: 1

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.selectedSsid
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 13
                        font.bold: true
                    }
                    Text {
                        text: root.selectedNetwork
                            ? root.securityLabel(root.selectedNetwork.security)
                                + " · " + Math.round(root.selectedNetwork.signalStrength * 100) + "%"
                            : "Enter password"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 36
                radius: 6
                color: Theme.base00
                border.width: 1
                border.color: passwordInput.activeFocus ? Theme.base0D : Theme.base02

                TextInput {
                    id: passwordInput
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 52
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.base05
                    selectionColor: root.tint(Theme.base0D, 0.35)
                    selectedTextColor: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 13
                    echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                    focus: root.selectedSsid.length > 0
                    onVisibleChanged: if (visible)
                        forceActiveFocus()
                    onTextChanged: root.password = text
                    onAccepted: root.connectSelected()
                    Keys.onEscapePressed: {
                        root.selectedSsid = "";
                        root.password = "";
                        root.showPassword = false;
                    }
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    visible: passwordInput.text.length === 0
                    text: "Password"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.showPassword ? "Hide" : "Show"
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 10
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.showPassword = !root.showPassword
                    }
                }
            }

            Row {
                spacing: 8

                Rectangle {
                    width: 96
                    height: 28
                    radius: 5
                    color: root.password.length > 0 ? Theme.base0D : Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Connect"
                        color: root.password.length > 0 ? Theme.base00 : Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 11
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: root.password.length > 0
                        onClicked: root.connectSelected()
                    }
                }
                Rectangle {
                    width: 78
                    height: 28
                    radius: 5
                    color: cancelArea.containsMouse ? Theme.base02 : Theme.base01
                    border.width: 1
                    border.color: Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: cancelArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            root.selectedSsid = "";
                            root.password = "";
                            root.showPassword = false;
                        }
                    }
                }
            }
        }
    }

    // ---- network list ----------------------------------------------------
    Text {
        visible: Networking.wifiEnabled && root.wifiDevice !== null && root.selectedSsid.length === 0
        width: parent.width
        text: "Available networks" + (root.networks.length > 0 ? "  ·  " + root.networks.length : "")
        color: Theme.base04
        font.family: Theme.font
        font.pixelSize: 11
        font.bold: true
    }

    ListView {
        visible: Networking.wifiEnabled && root.wifiDevice !== null && root.selectedSsid.length === 0
        width: parent.width
        height: Math.min(contentHeight, 300)
        clip: true
        spacing: 2
        model: root.networks
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: row
            required property var modelData
            readonly property bool connecting: row.modelData.stateChanging || (root.pendingSsid === row.modelData.name)
            width: ListView.view.width
            height: 42
            radius: 6
            color: row.modelData.connected ? root.tint(Theme.base0D, 0.14)
                : rowArea.containsMouse ? Theme.base01 : "transparent"
            border.width: row.modelData.connected ? 1 : 0
            border.color: root.tint(Theme.base0D, 0.45)

            Item {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8

                Text {
                    id: sigIcon
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18
                    horizontalAlignment: Text.AlignHCenter
                    text: root.signalIcon(row.modelData.signalStrength)
                    color: row.modelData.connected ? Theme.base0D
                        : row.modelData.signalStrength >= 0.35 ? Theme.base05 : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 16
                }

                Column {
                    anchors.left: sigIcon.right
                    anchors.leftMargin: 8
                    anchors.right: rowRight.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: row.modelData.name
                        color: row.modelData.connected ? Theme.base0D : Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                        font.bold: row.modelData.connected
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: row.connecting ? "Connecting…"
                            : root.securityLabel(row.modelData.security) + (row.modelData.known ? "  ·  Saved" : "")
                        color: row.connecting ? Theme.base0A : Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }

                Column {
                    id: rowRight
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        anchors.right: parent.right
                        text: Math.round(row.modelData.signalStrength * 100) + "%"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                    Text {
                        anchors.right: parent.right
                        text: row.modelData.connected ? "Connected" : root.signalQuality(row.modelData.signalStrength)
                        color: row.modelData.connected ? Theme.base0D : Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 9
                        font.bold: row.modelData.connected
                    }
                }
            }

            MouseArea {
                id: rowArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                enabled: !row.connecting
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        if (row.modelData.known && !row.modelData.connected)
                            row.modelData.forget();
                    } else {
                        root.activateNetwork(row.modelData);
                    }
                }
            }
        }
    }

    Text {
        visible: Networking.wifiEnabled && root.wifiDevice !== null
            && root.selectedSsid.length === 0 && root.networks.length === 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: "No networks found yet — scanning…"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 11
    }

    Text {
        visible: root.wifiDevice !== null && !Networking.wifiEnabled
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Wi-Fi is off. Turn it on to see nearby networks."
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 11
    }

    Text {
        visible: root.wifiDevice === null
        width: parent.width
        wrapMode: Text.WordWrap
        text: "No Wi-Fi adapter found."
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 11
    }

    Text {
        visible: Networking.wifiEnabled && root.wifiDevice !== null
            && root.selectedSsid.length === 0 && root.networks.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Click a network to connect · right-click a saved one to forget"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 10
    }
}
