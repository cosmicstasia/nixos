// Wi-Fi menu: connection summary (SSID, security, signal, IP, link speed,
// band/frequency), connectivity and captive-portal state, Wi-Fi toggle, band
// pinning, per-connection DNS provider pills, live scanned network list with
// signal strength and security labels, inline password form for secured
// networks, and right-click to forget saved ones. Opens from the bar's network
// item; right-click the bar item for nmtui.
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
            // Saved networks stay in the list without any access point nearby.
            .filter(n => n.name && n.name.length > 0 && (n.connected || n.signalStrength > 0))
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

    property var netDetails: ({})
    property string connectivity: "unknown"
    property string bandCurrent: ""
    property string bandSelected: "auto"
    property var bandAvailable: []
    property bool bandBusy: false
    property string dnsProvider: "DHCP"
    property string dnsServers: ""
    property string pendingDnsProvider: ""
    property bool customDnsOpen: false
    property string customDnsText: ""
    property string actionError: ""
    property string actionKind: ""
    property bool actionBusy: false
    property string bandActionError: ""

    readonly property bool hasCaptivePortal: root.connectivity === "portal"
    readonly property bool limitedConnectivity: root.connectivity === "limited"
    readonly property bool isWifiDetails: root.netDetails && root.netDetails.type === "wifi"
    readonly property bool canSelectBand: root.isWifiDetails
        && (root.bandAvailable.length > 1 || root.bandSelected !== "auto")
    readonly property string effectiveDnsProvider: root.pendingDnsProvider !== ""
        ? root.pendingDnsProvider : root.dnsProvider

    onSelectedSsidChanged: {
        // The field keeps its own text; never carry a password over.
        passwordInput.text = "";
        if (selectedSsid.length > 0)
            Qt.callLater(() => passwordInput.forceActiveFocus());
        else
            root.refocus();
    }
    onCustomDnsOpenChanged: if (!customDnsOpen)
        root.refocus()

    // The kinds connectWithPsk() can join.
    function takesPassword(net) {
        return net.security === WifiSecurityType.WpaPsk || net.security === WifiSecurityType.Wpa2Psk
            || net.security === WifiSecurityType.Sae;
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
        root.refreshExtras();
    }

    function parseKeyValues(raw) {
        const out = {};
        const lines = String(raw || "").split("\n");
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const tab = line.indexOf("\t");
            if (tab < 0)
                continue;
            out[line.substring(0, tab)] = line.substring(tab + 1).trim();
        }
        return out;
    }

    function refreshExtras() {
        if (!detailsProc.running)
            detailsProc.running = true;
        if (!bandStatusProc.running)
            bandStatusProc.running = true;
        if (!dnsStatusProc.running)
            dnsStatusProc.running = true;
    }

    function runAction(args) {
        if (actionProc.running) {
            root.actionError = "Another network change is still running";
            return;
        }
        root.actionError = "";
        root.bandActionError = "";
        root.actionBusy = true;
        actionProc.command = ["network-panel-ctl"].concat(args);
        actionProc.running = true;
    }

    function setBand(band) {
        if (!band || root.bandBusy || root.actionBusy)
            return;
        root.bandBusy = true;
        root.bandActionError = "";
        root.actionKind = "band";
        root.runAction(["band", String(band)]);
    }

    function setDns(provider) {
        if (!provider || root.actionBusy)
            return;
        if (provider === "Custom") {
            root.customDnsOpen = true;
            root.customDnsText = root.dnsServers;
            Qt.callLater(function() {
                customDnsInput.text = root.customDnsText;
                customDnsInput.selectAll();
                customDnsInput.forceActiveFocus();
            });
            return;
        }
        root.pendingDnsProvider = provider;
        root.actionKind = "dns";
        root.runAction(["dns", provider]);
    }

    function applyCustomDns() {
        const servers = root.customDnsText.trim().split(/[\s,]+/).filter(s => s.length > 0);
        if (servers.length === 0) {
            root.actionError = "Enter at least one IPv4 DNS server";
            return;
        }
        const bad = servers.find(s => !/^(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}$/.test(s));
        if (bad) {
            root.actionError = "“" + bad + "” is not an IPv4 address";
            return;
        }
        root.pendingDnsProvider = "Custom";
        root.customDnsOpen = false;
        root.actionKind = "dns";
        root.runAction(["dns", "Custom"].concat(servers));
    }

    function openPortal() {
        root.actionKind = "portal";
        root.runAction(["open-portal"]);
    }

    function speedTest() {
        const connection = root.connectedNetwork ? root.connectedNetwork.name
            : root.netDetails.ssid ? String(root.netDetails.ssid) : "";
        Ui.detail = "";
        PluginRegistry.open("speedtest", JSON.stringify({ connection: connection }));
    }

    function linkSummary() {
        const d = root.netDetails || {};
        const parts = [];
        if (d.band) {
            parts.push(d.band + " GHz");
        } else if (d.frequency) {
            parts.push(String(d.frequency) + " MHz");
        }
        if (d.bitrate)
            parts.push(String(d.bitrate));
        if (d.speed) {
            const mbps = parseInt(String(d.speed), 10);
            if (!isNaN(mbps)) {
                if (mbps >= 1000)
                    parts.push((mbps / 1000) + " Gbit/s");
                else
                    parts.push(mbps + " Mbit/s");
            }
        }
        return parts.join(" · ");
    }

    function connectivityLabel() {
        if (root.hasCaptivePortal)
            return "Captive portal — sign in required";
        if (root.limitedConnectivity)
            return "Limited connectivity";
        if (root.connectivity === "none")
            return "Offline";
        if (root.connectivity === "full")
            return "Internet connected";
        return "Checking connectivity…";
    }

    component Pill: Rectangle {
        id: pill
        property string label: ""
        property bool active: false
        property color accent: Theme.base0D
        signal clicked
        height: 26
        radius: 5
        opacity: enabled ? 1 : 0.45
        color: active ? accent : pillArea.containsMouse ? Theme.base02 : Theme.base01
        border.width: 1
        border.color: active ? accent : Theme.base02

        Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: pill.label
            color: pill.active ? Theme.base00 : Theme.base05
            font.family: Theme.font
            font.pixelSize: 10
            font.bold: pill.active
        }
        MouseArea {
            id: pillArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: pill.enabled
            onClicked: pill.clicked()
        }
    }

    component SectionLabel: Text {
        textFormat: Text.PlainText
        color: Theme.base04
        font.family: Theme.font
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 1.0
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
        if (!root.takesPassword(net)) {
            root.errorText = net.name + " needs more than a password. Right-click the Wi-Fi icon to set it up in nmtui.";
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

    Process {
        id: detailsProc
        command: ["network-panel-ctl", "details"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const parsed = root.parseKeyValues(text);
                root.netDetails = parsed;
                // Nothing is reported without a connection.
                root.connectivity = String(parsed.connectivity || "none");
                if (parsed.ip && parsed.type === "wifi")
                    root.ipAddress = String(parsed.ip);
            }
        }
    }

    Process {
        id: bandStatusProc
        command: ["network-panel-ctl", "band-status"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const values = root.parseKeyValues(text);
                if (!values.band && !values.available && root.bandBusy)
                    return;
                root.bandCurrent = values.band || "";
                root.bandSelected = values.selected || "auto";
                root.bandAvailable = (values.available || "").split(/\s+/).filter(s => s.length > 0);
            }
        }
    }

    Process {
        id: dnsStatusProc
        command: ["network-panel-ctl", "dns-status"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const values = root.parseKeyValues(text);
                if (values.provider)
                    root.dnsProvider = values.provider;
                root.dnsServers = values.servers || "";
            }
        }
    }

    Process {
        id: actionProc
        stderr: StdioCollector {
            id: actionErr
            waitForEnd: true
        }
        onExited: function(code) {
            const kind = root.actionKind;
            root.actionBusy = false;
            root.bandBusy = false;
            root.pendingDnsProvider = "";
            root.actionKind = "";
            if (code !== 0) {
                const message = String(actionErr.text || "").trim();
                if (kind === "band")
                    root.bandActionError = message || "Could not change Wi-Fi band";
                else if (kind === "dns")
                    root.actionError = message || "Could not change DNS";
                else if (kind === "portal")
                    root.actionError = message || "Could not open captive portal";
            }
            refreshKick.restart();
        }
    }

    Timer {
        id: extrasTimer
        interval: 2500
        running: Ui.detail === "network"
        repeat: true
        onTriggered: root.refreshExtras()
    }

    Timer {
        id: refreshKick
        interval: 220
        repeat: false
        onTriggered: {
            root.refreshExtras();
            if (Ui.detail === "network")
                ipProc.running = true;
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
                root.actionError = "";
                root.bandActionError = "";
                root.actionKind = "";
                root.customDnsOpen = false;
                scanRestart.restart();
                ipProc.running = true;
                root.refreshExtras();
            } else {
                root.selectedSsid = "";
                root.password = "";
                root.showPassword = false;
                root.customDnsOpen = false;
                root.actionError = "";
                root.bandActionError = "";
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
            const net = root.pendingNetwork;
            const name = root.pendingSsid;
            root.pendingSsid = "";
            root.pendingNetwork = null;
            pendingTimeout.stop();
            if (reason === ConnectionFailReason.WifiNetworkLost) {
                root.errorText = name + " is out of range.";
            } else if (net && root.takesPassword(net)) {
                // A profile now exists with the wrong password; ask again
                // instead of retrying it on every click.
                root.errorText = "Could not connect to " + name + ". Check the password.";
                root.selectedSsid = name;
            } else {
                root.errorText = "Could not connect to " + name + ".";
            }
        }
        function onConnectedChanged() {
            if (root.pendingNetwork && root.pendingNetwork.connected) {
                root.pendingSsid = "";
                root.pendingNetwork = null;
                root.errorText = "";
                pendingTimeout.stop();
                ipProc.running = true;
                root.refreshExtras();
            }
        }
    }

    Connections {
        target: root.wifiDevice
        function onConnectedChanged() {
            if (Ui.detail === "network") {
                ipProc.running = true;
                root.refreshExtras();
            }
        }
    }

    // A slow join can still succeed after it was reported as timed out.
    onConnectedNetworkChanged: if (connectedNetwork)
        root.errorText = ""

    // ---- header ----------------------------------------------------------
    Row {
        width: parent.width
        spacing: 10

        Text {
            textFormat: Text.PlainText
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
                textFormat: Text.PlainText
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
            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                visible: root.connectivity.length > 0 && root.connectivity !== "unknown"
                text: root.connectivityLabel()
                color: root.hasCaptivePortal ? Theme.base08
                    : root.limitedConnectivity ? Theme.base0A
                    : root.connectivity === "full" ? Theme.base0B : Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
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
        textFormat: Text.PlainText
        visible: root.errorText.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.errorText
        color: Theme.base08
        font.family: Theme.font
        font.pixelSize: 11
    }

    // ---- captive portal / connectivity banner ----------------------------
    Rectangle {
        visible: root.hasCaptivePortal || root.limitedConnectivity
        width: parent.width
        height: bannerColumn.implicitHeight + 18
        radius: 8
        color: root.tint(root.hasCaptivePortal ? Theme.base08 : Theme.base0A, 0.12)
        border.width: 1
        border.color: root.tint(root.hasCaptivePortal ? Theme.base08 : Theme.base0A, 0.55)

        Column {
            id: bannerColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 9
            spacing: 7

            Row {
                width: parent.width
                spacing: 8
                Text {
                    textFormat: Text.PlainText
                    text: root.hasCaptivePortal ? "\u{f033e}" : "\u{f071}"
                    color: root.hasCaptivePortal ? Theme.base08 : Theme.base0A
                    font.family: Theme.font
                    font.pixelSize: 15
                }
                Column {
                    width: parent.width - 28
                    spacing: 1
                    Text {
                        textFormat: Text.PlainText
                        text: root.hasCaptivePortal ? "Network sign-in required" : "Limited connectivity"
                        color: root.hasCaptivePortal ? Theme.base08 : Theme.base0A
                        font.family: Theme.font
                        font.pixelSize: 12
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: root.hasCaptivePortal
                            ? "A captive portal is blocking internet access. Open the sign-in page in your browser."
                            : "NetworkManager reports limited connectivity; some services may be unreachable."
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }

            Rectangle {
                visible: root.hasCaptivePortal
                width: 150
                height: 28
                radius: 5
                color: portalArea.containsMouse ? Theme.base08 : root.tint(Theme.base08, 0.75)
                Text {
                    anchors.centerIn: parent
                    text: "Open sign-in page"
                    color: Theme.base00
                    font.family: Theme.font
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    id: portalArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !root.actionBusy
                    onClicked: root.openPortal()
                }
            }
        }
    }

    Text {
        textFormat: Text.PlainText
        visible: root.actionError.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.actionError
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
                    textFormat: Text.PlainText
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
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.connectedNetwork ? root.connectedNetwork.name : ""
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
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
                textFormat: Text.PlainText
                visible: root.ipAddress.length > 0
                text: "IP address  " + root.ipAddress
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                textFormat: Text.PlainText
                visible: root.isWifiDetails && root.linkSummary().length > 0
                width: parent.width
                elide: Text.ElideRight
                text: "Link  " + root.linkSummary()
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

                Rectangle {
                    visible: root.connectedNetwork !== null
                    width: 74
                    height: 26
                    radius: 5
                    color: speedArea.containsMouse ? Theme.base02 : Theme.base00
                    border.width: 1
                    border.color: root.tint(Theme.base0D, 0.55)

                    Text {
                        anchors.centerIn: parent
                        text: "Speed test"
                        color: Theme.base0D
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: speedArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.speedTest()
                    }
                }
            }
        }
    }

    // ---- Wi-Fi band selection --------------------------------------------
    Column {
        visible: Networking.wifiEnabled && root.connectedNetwork !== null && root.isWifiDetails
            && (root.canSelectBand || root.bandCurrent.length > 0)
        width: parent.width
        spacing: 6

        Item {
            width: parent.width
            height: Math.max(bandTitle.implicitHeight, bandPills.implicitHeight)

            SectionLabel {
                id: bandTitle
                anchors.verticalCenter: parent.verticalCenter
                text: "Wi-Fi band"
            }

            Text {
                textFormat: Text.PlainText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.bandSelected === "auto"
                    ? (root.bandCurrent.length > 0 ? "Auto · current " + root.bandCurrent + " GHz" : "Auto")
                    : "Pinned to " + root.bandSelected + " GHz"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }

        Row {
            id: bandPills
            width: parent.width
            spacing: 6

            Pill {
                label: "Auto"
                width: 58
                active: root.bandSelected === "auto"
                enabled: !root.bandBusy && !root.actionBusy
                onClicked: root.setBand("auto")
            }

            Repeater {
                model: root.bandAvailable

                Pill {
                    required property string modelData
                    width: 58
                    label: modelData + " GHz"
                    active: root.bandSelected === modelData
                    enabled: !root.bandBusy && !root.actionBusy
                    onClicked: root.setBand(modelData)
                }
            }
        }

        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Reconnects, and stays set for this network."
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 9
        }

        Text {
            textFormat: Text.PlainText
            visible: root.bandActionError.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: root.bandActionError
            color: Theme.base08
            font.family: Theme.font
            font.pixelSize: 10
        }
    }

    // ---- DNS provider pills ----------------------------------------------
    Column {
        visible: root.netDetails && root.netDetails.iface !== undefined
            && String(root.netDetails.iface).length > 0
        width: parent.width
        spacing: 6

        Item {
            width: parent.width
            height: Math.max(dnsTitle.implicitHeight, dnsCurrent.implicitHeight)

            SectionLabel {
                id: dnsTitle
                anchors.verticalCenter: parent.verticalCenter
                text: "DNS provider"
            }

            Text {
                textFormat: Text.PlainText
                id: dnsCurrent
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.effectiveDnsProvider === "DHCP" ? "Automatic (DHCP)" : root.effectiveDnsProvider
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }

        Row {
            id: dnsPills
            width: parent.width
            spacing: 6

            Repeater {
                model: ["DHCP", "Cloudflare", "Google", "Quad9", "Custom"]

                Pill {
                    required property string modelData
                    width: (dnsPills.width - 24) / 5
                    label: modelData === "DHCP" ? "DHCP" : modelData
                    active: root.effectiveDnsProvider === modelData
                    enabled: !root.actionBusy
                    onClicked: root.setDns(modelData)
                }
            }
        }

        Text {
            textFormat: Text.PlainText
            visible: root.effectiveDnsProvider === "Custom" && root.dnsServers.length > 0 && !root.customDnsOpen
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Servers: " + root.dnsServers
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Rectangle {
            visible: root.customDnsOpen
            width: parent.width
            height: customDnsColumn.implicitHeight + 16
            radius: 6
            color: Theme.base01
            border.width: 1
            border.color: root.tint(Theme.base0D, 0.45)

            Column {
                id: customDnsColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 7

                Rectangle {
                    width: parent.width
                    height: 32
                    radius: 5
                    color: Theme.base00
                    border.width: 1
                    border.color: customDnsInput.activeFocus ? Theme.base0D : Theme.base02

                    TextInput {
                        id: customDnsInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.base05
                        selectionColor: root.tint(Theme.base0D, 0.35)
                        selectedTextColor: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                        onTextChanged: root.customDnsText = text
                        onAccepted: root.applyCustomDns()
                        Keys.onEscapePressed: function(event) {
                            root.customDnsOpen = false;
                            event.accepted = true;
                        }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        visible: customDnsInput.text.length === 0
                        text: "Custom DNS IPv4, e.g. 192.168.1.1 1.1.1.1"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }

                Row {
                    spacing: 8
                    Rectangle {
                        width: 70
                        height: 26
                        radius: 5
                        color: applyDnsArea.containsMouse ? Theme.base0D : Theme.base02
                        Text {
                            anchors.centerIn: parent
                            text: "Apply"
                            color: Theme.base00
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.bold: true
                        }
                        MouseArea {
                            id: applyDnsArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.applyCustomDns()
                        }
                    }
                    Rectangle {
                        width: 70
                        height: 26
                        radius: 5
                        color: cancelDnsArea.containsMouse ? Theme.base02 : Theme.base01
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
                            id: cancelDnsArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.customDnsOpen = false
                        }
                    }
                }
            }
        }

        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Stays set for this network. DHCP uses the network's own servers."
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 9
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
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.selectedSsid
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 13
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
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
                    textFormat: Text.PlainText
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
        textFormat: Text.PlainText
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
                    textFormat: Text.PlainText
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
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: row.modelData.name
                        color: row.modelData.connected ? Theme.base0D : Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                        font.bold: row.modelData.connected
                    }
                    Text {
                        textFormat: Text.PlainText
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
                        textFormat: Text.PlainText
                        anchors.right: parent.right
                        text: Math.round(row.modelData.signalStrength * 100) + "%"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                    Text {
                        textFormat: Text.PlainText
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
