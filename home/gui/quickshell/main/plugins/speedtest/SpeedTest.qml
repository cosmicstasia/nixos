// Internet speed-test overlay: two animated dials with auto-expanding scale,
// digital readouts, a run-again button, and live progress streamed as JSON
// lines by `speedtest-stream` (librespeed-cli --json-stream). Dismissing the
// overlay stops the process so transfers never continue behind the scrim.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../Ui"
import "../.."

Panel {
    id: root

    property bool running: false
    property bool expectedStop: false
    property bool pendingRun: false
    property string phase: ""
    property string connectionName: ""
    property real downloadMbps: 0
    property real uploadMbps: 0
    property real pingMs: -1
    property real jitterMs: -1
    property string error: ""
    property string stderrText: ""
    property var scaleStops: [100, 250, 500, 1000, 2500, 5000, 10000]
    property real fullScale: 100

    readonly property bool failed: root.error.length > 0
    readonly property color onScrim: Theme.base05
    readonly property color onScrimDim: Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.58)
    readonly property color onScrimUrgent: Theme.base08
    readonly property color accentColor: Theme.base0D

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function parsePayload(raw) {
        try {
            const value = JSON.parse(String(raw || "{}"));
            return value && typeof value === "object" ? value : {};
        } catch (e) {
            return {};
        }
    }

    function resetScale() {
        root.fullScale = root.scaleStops[0];
    }

    function expandScale(value) {
        const v = Number(value || 0);
        for (let i = 0; i < root.scaleStops.length; i++) {
            if (v <= root.scaleStops[i] * 0.92) {
                if (root.scaleStops[i] > root.fullScale)
                    root.fullScale = root.scaleStops[i];
                return;
            }
        }
        root.fullScale = root.scaleStops[root.scaleStops.length - 1];
    }

    function phaseText() {
        switch (root.phase) {
        case "ping": return "Measuring latency";
        case "download": return "Measuring download";
        case "upload": return "Measuring upload";
        case "done": return "Complete";
        }
        return root.running ? "Connecting" : "";
    }

    function handleLine(line) {
        let ev = null;
        try { ev = JSON.parse(String(line || "")); } catch (e) { ev = null; }
        if (!ev || typeof ev !== "object")
            return;
        if (ev.event === "phase") {
            root.phase = String(ev.phase || "");
        } else if (ev.event === "progress") {
            const mbps = Number(ev.mbps || 0);
            if (!isFinite(mbps) || mbps < 0)
                return;
            if (ev.phase === "download")
                root.downloadMbps = mbps;
            else if (ev.phase === "upload")
                root.uploadMbps = mbps;
        } else if (ev.event === "result") {
            const reports = ev.reports;
            if (Array.isArray(reports) && reports.length > 0) {
                const report = reports[0] || {};
                if (isFinite(Number(report.download)))
                    root.downloadMbps = Number(report.download);
                if (isFinite(Number(report.upload)))
                    root.uploadMbps = Number(report.upload);
                if (isFinite(Number(report.ping)))
                    root.pingMs = Number(report.ping);
                if (isFinite(Number(report.jitter)))
                    root.jitterMs = Number(report.jitter);
            }
            root.phase = "done";
        }
    }

    function stopTest() {
        root.pendingRun = false;
        root.phase = "";
        root.running = false;
        watchdog.stop();
        if (speedProc.running) {
            root.expectedStop = true;
            speedProc.running = false;
        }
    }

    function runTest() {
        if (speedProc.running) {
            if (root.expectedStop)
                root.pendingRun = true;
            return;
        }
        root.error = "";
        root.stderrText = "";
        root.downloadMbps = 0;
        root.uploadMbps = 0;
        root.pingMs = -1;
        root.jitterMs = -1;
        root.phase = "ping";
        root.running = true;
        root.expectedStop = false;
        root.resetScale();
        speedProc.command = ["speedtest-stream"];
        speedProc.running = true;
        watchdog.restart();
    }

    function detectConnection() {
        if (statusProc.running)
            return;
        statusProc.running = true;
    }

    onOpenedChanged: {
        if (root.opened) {
            root.error = "";
            const payload = root.parsePayload(root.payload);
            root.connectionName = payload.connection !== undefined && payload.connection !== null
                ? String(payload.connection) : "";
            if (root.connectionName.length === 0)
                root.detectConnection();
            root.resetScale();
            root.runTest();
            Qt.callLater(function() {
                if (!root.opened)
                    return;
                keyCatcher.forceActiveFocus();
                leftDial.ignite();
                rightDial.ignite();
            });
        } else {
            root.stopTest();
        }
    }

    onClosed: root.stopTest()

    onDownloadMbpsChanged: root.expandScale(root.downloadMbps)
    onUploadMbpsChanged: root.expandScale(root.uploadMbps)

    Behavior on fullScale {
        NumberAnimation { duration: 400; easing.type: Easing.OutCubic }
    }

    component SpeedDial: Item {
        id: dial

        property string label: ""
        property real value: 0
        property bool live: false
        property real shown: 0

        readonly property real diameter: 210
        readonly property real dialStart: 135
        readonly property real dialSweep: 270
        readonly property int tickCount: 46
        readonly property real arcWidth: 6
        readonly property real arcRadius: diameter / 2 - arcWidth
        readonly property bool engaged: live || value > 0
        readonly property real fraction: root.fullScale > 0
            ? Math.max(0, Math.min(1, shown / root.fullScale)) : 0
        readonly property bool arcVisible: fraction > 0.004
        readonly property real reading: ignition.running ? value : shown

        width: diameter
        height: diameter
        opacity: engaged ? 1 : 0.5

        Behavior on opacity {
            NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
        }

        onValueChanged: if (!ignition.running)
            shown = value

        function ignite() {
            ignition.restart();
        }

        Behavior on shown {
            enabled: !ignition.running
            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
        }

        SequentialAnimation {
            id: ignition
            NumberAnimation {
                target: dial
                property: "shown"
                to: root.fullScale
                duration: 520
                easing.type: Easing.InOutCubic
            }
            NumberAnimation {
                target: dial
                property: "shown"
                to: 0
                duration: 620
                easing.type: Easing.OutCubic
            }
            onFinished: dial.shown = dial.value
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: dial.arcWidth
                strokeColor: root.tint(root.onScrim, 0.14)
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: dial.arcRadius
                    radiusY: dial.arcRadius
                    startAngle: dial.dialStart
                    sweepAngle: dial.dialSweep
                }
            }

            ShapePath {
                strokeWidth: dial.arcWidth * 3
                strokeColor: dial.arcVisible
                    ? root.tint(root.accentColor, 0.2) : "transparent"
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: dial.arcRadius
                    radiusY: dial.arcRadius
                    startAngle: dial.dialStart
                    sweepAngle: dial.dialSweep * dial.fraction
                }
            }

            ShapePath {
                strokeWidth: dial.arcWidth
                strokeColor: dial.arcVisible ? root.accentColor : "transparent"
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: dial.arcRadius
                    radiusY: dial.arcRadius
                    startAngle: dial.dialStart
                    sweepAngle: dial.dialSweep * dial.fraction
                }
            }
        }

        Repeater {
            model: dial.tickCount
            Item {
                required property int index
                readonly property bool major: index % 5 === 0
                anchors.fill: parent
                rotation: dial.dialStart + (index / (dial.tickCount - 1)) * dial.dialSweep - 270

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: dial.arcWidth * 2 + (parent.major ? 0 : 2)
                    width: parent.major ? 2 : 1
                    height: parent.major ? 10 : 6
                    radius: width / 2
                    color: parent.major
                        ? root.tint(root.onScrim, 0.32)
                        : root.tint(root.onScrim, 0.13)
                }
            }
        }

        Item {
            anchors.fill: parent
            rotation: dial.dialStart + dial.fraction * dial.dialSweep - 270

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: dial.arcWidth * 2 + 10
                width: 3
                height: dial.diameter * 0.3
                radius: width / 2

                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.accentColor }
                    GradientStop { position: 0.55; color: root.accentColor }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.verticalCenter
            anchors.topMargin: 14
            spacing: 0

            Text {
                textFormat: Text.PlainText
                anchors.horizontalCenter: parent.horizontalCenter
                text: dial.reading < 10
                    ? dial.reading.toFixed(1) : String(Math.round(dial.reading))
                color: root.onScrim
                font.family: Theme.font
                font.pixelSize: 28
                font.bold: true
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Mbps"
                color: root.onScrimDim
                font.family: Theme.font
                font.pixelSize: 11
            }
        }

        Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: dial.label
            color: root.onScrimDim
            font.family: Theme.font
            font.pixelSize: 11
            font.bold: true
            font.letterSpacing: 1.5
        }
    }

    PanelWindow {
        id: overlay
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        visible: root.opened
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "network-speedtest"
        WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            color: root.tint(Theme.base00, 0.88)

            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }
        }

        Item {
            id: keyCatcher
            anchors.fill: parent
            focus: true

            Keys.onEscapePressed: root.close()
            Keys.onReturnPressed: {
                if (!root.running)
                    root.runTest();
            }
            Keys.onEnterPressed: {
                if (!root.running)
                    root.runTest();
            }

            Item {
                id: cluster
                anchors.centerIn: parent
                width: content.implicitWidth
                height: content.implicitHeight
                scale: Math.min(1,
                    (keyCatcher.width - 32) / Math.max(1, width),
                    (keyCatcher.height - 32) / Math.max(1, height))

                MouseArea {
                    anchors.fill: parent
                    onClicked: {}
                }

                Column {
                    id: content
                    anchors.fill: parent
                    spacing: 14

                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        visible: root.connectionName.length > 0
                        text: root.connectionName.toUpperCase()
                        color: root.onScrimDim
                        font.family: Theme.font
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 2
                    }

                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        visible: root.phaseText().length > 0
                        text: root.phaseText()
                        color: root.onScrimDim
                        font.family: Theme.font
                        font.pixelSize: 11
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 48

                        SpeedDial {
                            id: leftDial
                            label: "DOWNLOAD"
                            value: root.downloadMbps
                            live: root.running && root.phase === "download"
                        }

                        SpeedDial {
                            id: rightDial
                            label: "UPLOAD"
                            value: root.uploadMbps
                            live: root.running && root.phase === "upload"
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.pingMs >= 0
                        text: "Ping " + (root.pingMs >= 10 ? Math.round(root.pingMs) : root.pingMs.toFixed(1))
                            + " ms" + (root.jitterMs >= 0 ? " · Jitter " + (root.jitterMs >= 10
                                ? Math.round(root.jitterMs) : root.jitterMs.toFixed(1)) + " ms" : "")
                        color: root.onScrimDim
                        font.family: Theme.font
                        font.pixelSize: 11
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: runAgainText.implicitWidth + 30
                        height: 30
                        radius: 5
                        enabled: !root.running
                        opacity: root.running ? 0 : 1
                        color: runAgainArea.containsMouse ? root.tint(root.accentColor, 0.35)
                            : root.tint(root.onScrim, 0.06)
                        border.width: 1
                        border.color: root.tint(root.accentColor, 0.7)

                        Behavior on opacity {
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }

                        Text {
                            id: runAgainText
                            anchors.centerIn: parent
                            text: "Run again"
                            color: root.onScrim
                            font.family: Theme.font
                            font.pixelSize: 12
                        }
                        MouseArea {
                            id: runAgainArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !root.running
                            onClicked: root.runTest()
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        width: Math.min(440, keyCatcher.width - 48)
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.failed
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        text: root.error
                        color: root.onScrimUrgent
                        font.family: Theme.font
                        font.pixelSize: 12
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Esc or click outside to close · Enter to run again"
                        color: root.onScrimDim
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }
        }
    }

    Process {
        id: speedProc
        stdout: SplitParser {
            onRead: function(line) { root.handleLine(line); }
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                root.stderrText = String(text || "").trim();
            }
        }
        onExited: function(code) {
            watchdog.stop();
            if (root.pendingRun) {
                root.pendingRun = false;
                root.expectedStop = false;
                if (root.opened)
                    Qt.callLater(root.runTest);
                return;
            }
            if (root.expectedStop) {
                root.expectedStop = false;
                return;
            }
            root.running = false;
            if (code !== 0) {
                root.phase = "";
                root.error = root.stderrText.length > 0 ? root.stderrText : "Speed test failed";
            }
        }
    }

    Timer {
        id: watchdog
        interval: 120000
        repeat: false
        onTriggered: {
            root.stopTest();
            root.error = "Speed test timed out";
        }
    }

    Process {
        id: statusProc
        command: ["network-panel-ctl", "details"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const lines = String(text || "").split("\n");
                const fields = {};
                for (let i = 0; i < lines.length; i++) {
                    const tab = lines[i].indexOf("\t");
                    if (tab > 0)
                        fields[lines[i].substring(0, tab)] = lines[i].substring(tab + 1).trim();
                }
                if (fields.type === "wifi")
                    root.connectionName = fields.ssid || "Wi-Fi";
                else if (fields.type === "ethernet")
                    root.connectionName = fields.connection || "Ethernet";
            }
        }
    }
}
