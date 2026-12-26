// Wi-Fi share overlay: detects the active NetworkManager Wi-Fi connection
// through the `wifi-qr` helper, draws its WIFI: QR matrix natively, and hides
// the password until explicitly revealed. Enterprise (802.1X) networks are
// rejected by the helper. Esc or a click on the scrim dismisses.
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "WifiQrModel.js" as Model

Panel {
    id: root

    property string iface: ""
    property string ssid: ""
    property bool secured: false
    property var qrRows: []
    property int qrSize: 0
    property string errorText: ""
    property bool loading: false
    property string password: ""
    property bool passwordVisible: false
    property string passwordError: ""

    readonly property bool showingQr: root.qrSize > 0 && !root.loading && root.errorText === ""

    function luminance(c) {
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
    }
    readonly property color qrBackground: luminance(Theme.base07) >= luminance(Theme.base00) ? Theme.base07 : Theme.base00
    readonly property color qrForeground: luminance(Theme.base07) >= luminance(Theme.base00) ? Theme.base00 : Theme.base07

    function parsePayload(raw) {
        try {
            const value = JSON.parse(String(raw || "{}"));
            return value && typeof value === "object" ? value : {};
        } catch (e) {
            return {};
        }
    }

    function resetState() {
        if (qrProc.running) {
            qrProc.expectedStop = true;
            qrProc.running = false;
        }
        if (pwProc.running) {
            pwProc.expectedStop = true;
            pwProc.running = false;
        }
        root.iface = "";
        root.ssid = "";
        root.secured = false;
        root.qrRows = [];
        root.qrSize = 0;
        root.errorText = "";
        root.loading = false;
        root.password = "";
        root.passwordVisible = false;
        root.passwordError = "";
    }

    function prepare() {
        root.resetState();
        const payload = root.parsePayload(root.payload);
        root.ssid = payload.ssid !== undefined && payload.ssid !== null ? String(payload.ssid) : "";
        root.generate(String(payload.iface || ""));
    }

    function generate(requestedIface) {
        const raw = String(requestedIface || "").trim();
        const valid = /^[A-Za-z0-9][A-Za-z0-9_.:-]*$/.test(raw) ? raw : "";
        if (raw !== "" && valid === "") {
            root.loading = false;
            root.errorText = "Invalid Wi-Fi interface";
            return;
        }

        root.qrSize = 0;
        root.qrRows = [];
        root.errorText = "";
        root.loading = true;
        root.iface = valid;
        root.secured = false;
        root.password = "";
        root.passwordVisible = false;
        root.passwordError = "";

        if (pwProc.running) {
            pwProc.expectedStop = true;
            pwProc.running = false;
        }
        qrProc.expectedStop = false;
        qrProc.command = valid.length > 0 ? ["wifi-qr", "--meta", valid] : ["wifi-qr", "--meta"];
        qrProc.running = true;
    }

    function updateQr(raw) {
        if (!root.opened || qrProc.expectedStop)
            return;
        const parsed = Model.parseQrOutput(raw);
        root.qrRows = parsed.matrix.rows;
        root.qrSize = parsed.matrix.size;
        if (parsed.meta.ssid !== "")
            root.ssid = parsed.meta.ssid;
        if (parsed.meta.iface !== "")
            root.iface = parsed.meta.iface;
        root.secured = parsed.meta.security !== "" && parsed.meta.security !== "nopass";
        if (root.qrSize > 0)
            root.errorText = "";
    }

    function togglePassword() {
        if (root.passwordVisible) {
            root.passwordVisible = false;
            return;
        }
        if (root.password.length > 0) {
            root.passwordVisible = true;
            return;
        }
        if (!root.secured || root.iface.length === 0 || pwProc.running)
            return;
        root.passwordError = "";
        pwProc.expectedStop = false;
        pwProc.command = ["wifi-qr", "--password", root.iface];
        pwProc.running = true;
    }

    OverlayWindow {
        id: overlay
        shown: root.opened
        title: root.ssid.length > 0 ? root.ssid : "Share Wi-Fi"
        cardWidth: 380
        onDismissed: root.close()
        onShownChanged: {
            if (shown)
                root.prepare();
            else
                root.resetState();
        }

        Column {
            width: parent.width
            spacing: 12

            Text {
                visible: root.loading
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Generating QR code…"
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 12
            }

            Text {
                textFormat: Text.PlainText
                visible: root.errorText.length > 0
                width: parent.width
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: root.errorText
                color: Theme.base08
                font.family: Theme.font
                font.pixelSize: 12
            }

            Rectangle {
                id: qrBox
                visible: root.showingQr
                readonly property int moduleSize: root.qrSize > 0
                    ? Math.max(4, Math.floor(240 / root.qrSize))
                    : 0
                width: root.qrSize * moduleSize
                height: width
                x: Math.max(0, (parent.width - width) / 2)
                radius: 4
                color: root.qrBackground

                Grid {
                    anchors.fill: parent
                    columns: root.qrSize
                    LayoutMirroring.enabled: false

                    Repeater {
                        model: root.qrSize * root.qrSize

                        Rectangle {
                            required property int index
                            readonly property int matrixRow: Math.floor(index / root.qrSize)
                            readonly property int matrixColumn: index % root.qrSize

                            width: qrBox.moduleSize
                            height: qrBox.moduleSize
                            color: (root.qrRows[matrixRow] || "").charAt(matrixColumn) === "1"
                                ? root.qrForeground
                                : "transparent"
                        }
                    }
                }
            }

            Text {
                visible: root.showingQr
                width: parent.width
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: "Scan this code to join the Wi-Fi network"
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 12
            }

            Rectangle {
                visible: root.showingQr && root.secured
                width: parent.width
                height: passwordColumn.implicitHeight + 18
                radius: 6
                color: Theme.base01
                border.width: 1
                border.color: Theme.base02

                Column {
                    id: passwordColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 4

                    Text {
                        text: "Password"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                    }

                    Row {
                        width: parent.width
                        spacing: 8

                        Text {
                            textFormat: Text.PlainText
                            width: parent.width - revealText.width - 8
                            text: root.passwordError.length > 0
                                ? root.passwordError
                                : root.passwordVisible
                                    ? (root.password.length > 0 ? root.password : "(none)")
                                    : "••••••••"
                            color: root.passwordError.length > 0 ? Theme.base08 : Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 13
                            wrapMode: Text.WrapAnywhere
                        }

                        Text {
                            textFormat: Text.PlainText
                            id: revealText
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.passwordVisible ? "Hide" : "Show"
                            color: Theme.base0D
                            font.family: Theme.font
                            font.pixelSize: 11

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.togglePassword()
                            }
                        }
                    }
                }
            }

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Esc or click outside to close"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
    }

    Process {
        id: qrProc
        property bool expectedStop: false
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (!qrProc.expectedStop) root.updateQr(text)
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (root.opened && !qrProc.expectedStop) {
                const message = String(text || "").trim();
                if (message.length > 0 && root.qrSize === 0)
                    root.errorText = message;
            }
        }
        onExited: function(exitCode) {
            if (qrProc.expectedStop)
                return;
            root.loading = false;
            if (!root.opened)
                return;
            if (exitCode !== 0 || root.qrSize === 0) {
                root.qrSize = 0;
                root.qrRows = [];
                if (root.errorText.length === 0)
                    root.errorText = "Could not generate a Wi-Fi QR code";
            }
        }
    }

    Process {
        id: pwProc
        property bool expectedStop: false
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (root.opened && !pwProc.expectedStop) {
                const value = String(text || "").replace(/\n$/, "");
                if (value.length > 0) {
                    root.password = value;
                    root.passwordError = "";
                    root.passwordVisible = true;
                }
            }
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (root.opened && !pwProc.expectedStop) {
                const message = String(text || "").trim();
                if (message.length > 0 && root.password.length === 0)
                    root.passwordError = message;
            }
        }
        onExited: function(exitCode) {
            if (pwProc.expectedStop || !root.opened)
                return;
            if (exitCode !== 0 && root.password.length === 0)
                root.passwordError = "Could not read the Wi-Fi password";
            else if (root.password.length === 0)
                root.passwordError = "No password is stored for this network";
        }
    }
}
