// Battery details: percentage, charging state, time estimate, UPower charge &
// power history chart, interactive charge thresholds, and battery health stats.
// Opens from the bar's battery item.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

DetailPanel {
    id: root

    detailName: "battery"
    panelWidth: 388

    readonly property var dev: UPower.displayDevice
    readonly property real frac: dev ? (dev.percentage > 1 ? dev.percentage / 100 : dev.percentage) : 0
    readonly property bool charging: dev && dev.state === UPowerDeviceState.Charging
    readonly property bool full: dev && dev.state === UPowerDeviceState.FullyCharged

    // UPower D-Bus state
    property string batteryPath: "/org/freedesktop/UPower/devices/battery_BAT0"
    property bool _pathResolved: false
    property string metric: "charge" // "charge" | "rate"
    property int timespan: 86400     // 21600 (6h) | 86400 (24h) | 604800 (7d)
    property real health: -1
    property string batteryModel: ""
    // The Dell's firmware silently raises anything lower.
    property int minStart: 0
    property int minEnd: 50
    property var historyPoints: []   // sorted ascending: [{ t, v, s }]
    property bool historyLoading: false
    property string historyError: ""
    property int hoverIndex: -1

    // Extra battery properties from UPower D-Bus
    property int chargeCycles: -1
    property real voltage: -1
    property real energyRate: -1

    // Charge threshold state (read directly from sysfs so it's always exact)
    property bool thresholdSupported: false
    property bool thresholdHasStart: false
    property int thresholdStart: 90
    property int thresholdEnd: 100
    property int pendingStart: 90
    property int pendingEnd: 100
    property bool thresholdBusy: false
    property string thresholdMsg: ""
    property bool thresholdIsError: false

    readonly property bool thresholdDirty: thresholdSupported && (
        (thresholdHasStart && pendingStart !== thresholdStart) ||
        pendingEnd !== thresholdEnd
    )

    readonly property var presets: [
        { label: "60–80%", hint: "Lifespan", start: 60, end: 80 },
        { label: "70–80%", hint: "Balanced", start: 70, end: 80 },
        { label: "80–90%", hint: "Daily", start: 80, end: 90 },
        { label: "90–100%", hint: "Full", start: 90, end: 100 }
    ]

    function stateText(state) {
        const s = state !== undefined ? state : (root.dev ? root.dev.state : -1);
        switch (s) {
        case UPowerDeviceState.Charging:
        case 1:
            return "Charging";
        case UPowerDeviceState.Discharging:
        case 2:
            return "On battery";
        case UPowerDeviceState.FullyCharged:
        case 4:
            return "Fully charged";
        case UPowerDeviceState.PendingCharge:
        case 5:
            return "Pending charge";
        case UPowerDeviceState.PendingDischarge:
        case 6:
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

    function rgba(c, a) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")";
    }

    function stateColor(s, val) {
        if (s === 1)
            return Theme.base0B;
        if (s === 2)
            return root.metric === "charge" && val < 15 ? Theme.base08 : Theme.base0D;
        if (s === 4)
            return Theme.base0A;
        if (s === 5)
            return Theme.base0C;
        return Theme.base04;
    }

    function fmtAxisTime(unixSec) {
        const d = new Date(unixSec * 1000);
        if (root.timespan >= 172800)
            return Qt.formatDateTime(d, "ddd h AP");
        return Qt.formatDateTime(d, "h:mm AP");
    }

    function fmtTooltipTime(unixSec) {
        const d = new Date(unixSec * 1000);
        if (root.timespan >= 172800)
            return Qt.formatDateTime(d, "ddd MMM d, h:mm AP");
        return Qt.formatDateTime(d, "h:mm AP");
    }

    function refreshAll() {
        root.hoverIndex = -1;
        root.thresholdMsg = "";
        root.thresholdIsError = false;
        thresholdProc.running = false;
        thresholdProc.running = true;
        if (!root._pathResolved) {
            discoverProc.running = false;
            discoverProc.running = true;
        } else {
            root.fetchHistory();
            root.fetchDetails();
        }
    }

    function fetchHistory() {
        root.historyLoading = true;
        root.historyError = "";
        historyProc.command = [
            "busctl", "--system", "-j", "call",
            "org.freedesktop.UPower",
            root.batteryPath,
            "org.freedesktop.UPower.Device",
            "GetHistory", "suu",
            root.metric, String(root.timespan), "120"
        ];
        historyProc.running = false;
        historyProc.running = true;
    }

    function fetchDetails() {
        detailsProc.command = [
            "sh", "-c",
            "p=\"$1\"; " +
            "c=$(busctl --system get-property org.freedesktop.UPower \"$p\" org.freedesktop.UPower.Device ChargeCycles 2>/dev/null | awk '{print $2}'); " +
            "v=$(busctl --system get-property org.freedesktop.UPower \"$p\" org.freedesktop.UPower.Device Voltage 2>/dev/null | awk '{print $2}'); " +
            "r=$(busctl --system get-property org.freedesktop.UPower \"$p\" org.freedesktop.UPower.Device EnergyRate 2>/dev/null | awk '{print $2}'); " +
            // DisplayDevice, which the rest of the panel uses, has neither.
            "h=$(busctl --system get-property org.freedesktop.UPower \"$p\" org.freedesktop.UPower.Device Capacity 2>/dev/null | awk '{print $2}'); " +
            "m=$(busctl --system -j get-property org.freedesktop.UPower \"$p\" org.freedesktop.UPower.Device Model 2>/dev/null | sed -n 's/.*\"data\":\"\\([^\"]*\\)\".*/\\1/p'); " +
            "printf '%s %s %s %s %s\\n' \"${c:--1}\" \"${v:--1}\" \"${r:--1}\" \"${h:--1}\" \"$m\"",
            "_", root.batteryPath
        ];
        detailsProc.running = false;
        detailsProc.running = true;
    }

    function selectPreset(start, end) {
        root.pendingEnd = Math.max(root.minEnd, Math.min(100, end));
        root.pendingStart = root.thresholdHasStart
            ? Math.max(root.minStart, Math.min(root.pendingEnd - 5, start))
            : 0;
        root.thresholdMsg = "";
        root.thresholdIsError = false;
    }

    function adjustStart(delta) {
        const next = Math.max(root.minStart, Math.min(root.pendingEnd - 5, root.pendingStart + delta));
        root.pendingStart = next;
        root.thresholdMsg = "";
        root.thresholdIsError = false;
    }

    function adjustEnd(delta) {
        const next = Math.max(root.minEnd, Math.min(100, root.pendingEnd + delta));
        root.pendingEnd = next;
        if (root.thresholdHasStart && root.pendingStart > next - 5)
            root.pendingStart = Math.max(root.minStart, next - 5);
        root.thresholdMsg = "";
        root.thresholdIsError = false;
    }

    function applyThresholds() {
        if (root.thresholdBusy || !root.thresholdSupported)
            return;
        const s = root.thresholdHasStart ? root.pendingStart : 0;
        const e = root.pendingEnd;
        root.thresholdBusy = true;
        root.thresholdMsg = "Applying " + (root.thresholdHasStart ? (s + "–" + e + "%") : (e + "%")) + "…";
        root.thresholdIsError = false;
        applyProc.command = ["systemctl", "start", "battery-threshold-apply@" + s + "-" + e + ".service"];
        applyProc.running = false;
        applyProc.running = true;
    }

    onOpenedChanged: {
        if (opened)
            root.refreshAll();
    }

    onMetricChanged: {
        root.hoverIndex = -1;
        if (root.opened)
            root.fetchHistory();
    }

    onTimespanChanged: {
        root.hoverIndex = -1;
        if (root.opened)
            root.fetchHistory();
    }

    Process {
        id: discoverProc
        command: [
            "busctl", "--system", "-j", "call",
            "org.freedesktop.UPower", "/org/freedesktop/UPower",
            "org.freedesktop.UPower", "EnumerateDevices"
        ]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    const list = parsed.data && parsed.data[0] ? parsed.data[0] : [];
                    const found = list.find(p => String(p).indexOf("battery_") !== -1);
                    if (found)
                        root.batteryPath = String(found);
                } catch (e) {
                    // Keep default BAT0 path.
                }
                root._pathResolved = true;
                root.fetchHistory();
                root.fetchDetails();
            }
        }
    }

    Process {
        id: historyProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                root.historyLoading = false;
                try {
                    const parsed = JSON.parse(text);
                    const raw = parsed.data && parsed.data[0] ? parsed.data[0] : [];
                    const pts = [];
                    for (let i = 0; i < raw.length; i++) {
                        const row = raw[i];
                        const t = Number(row[0]);
                        const v = Number(row[1]);
                        const s = Number(row[2]);
                        // UPower marks gaps with an empty "unknown" point.
                        if (isFinite(t) && t > 0 && isFinite(v) && !(s === 0 && v === 0))
                            pts.push({ t: t, v: v, s: s });
                    }
                    pts.sort((a, b) => a.t - b.t);
                    root.historyPoints = pts;
                    root.historyError = "";
                } catch (e) {
                    root.historyPoints = [];
                    root.historyError = "No history available";
                }
                chart.requestPaint();
            }
        }
        onExited: code => {
            if (code !== 0) {
                root.historyLoading = false;
                root.historyError = "Could not load battery history";
                chart.requestPaint();
            }
        }
    }

    Process {
        id: detailsProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const parts = text.trim().split(/\s+/);
                if (parts.length >= 3) {
                    const c = parseInt(parts[0], 10);
                    const v = parseFloat(parts[1]);
                    const r = parseFloat(parts[2]);
                    root.chargeCycles = isNaN(c) ? -1 : c;
                    root.voltage = isNaN(v) ? -1 : v;
                    root.energyRate = isNaN(r) ? -1 : r;
                    const h = parseFloat(parts[3]);
                    root.health = isNaN(h) ? -1 : h;
                    root.batteryModel = parts.slice(4).join(" ");
                }
            }
        }
    }

    Process {
        id: thresholdProc
        command: [
            "sh", "-c",
            "case \"$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)\" in Dell*) ms=50; me=55;; *) ms=0; me=50;; esac; " +
            "for b in /sys/class/power_supply/BAT*; do " +
            "  if [ -r \"$b/charge_control_end_threshold\" ]; then " +
            "    e=$(cat \"$b/charge_control_end_threshold\" 2>/dev/null || echo 100); " +
            "    if [ -r \"$b/charge_control_start_threshold\" ]; then " +
            "      s=$(cat \"$b/charge_control_start_threshold\" 2>/dev/null || echo 0); " +
            "      printf '{\"supported\":true,\"hasStart\":true,\"start\":%s,\"end\":%s,\"minStart\":%s,\"minEnd\":%s}\\n' \"$s\" \"$e\" $ms $me; " +
            "    else " +
            "      printf '{\"supported\":true,\"hasStart\":false,\"start\":0,\"end\":%s,\"minStart\":0,\"minEnd\":%s}\\n' \"$e\" $me; " +
            "    fi; " +
            "    exit 0; " +
            "  fi; " +
            "done; " +
            "printf '{\"supported\":false,\"hasStart\":false,\"start\":0,\"end\":100}\\n'"
        ]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim());
                    root.thresholdSupported = d.supported === true;
                    root.thresholdHasStart = d.hasStart === true;
                    root.thresholdStart = Number(d.start) || 0;
                    root.thresholdEnd = Number(d.end) || 100;
                    root.minStart = Number(d.minStart) || 0;
                    root.minEnd = Number(d.minEnd) || 50;
                    root.pendingStart = root.thresholdStart;
                    root.pendingEnd = root.thresholdEnd;
                } catch (e) {
                    root.thresholdSupported = false;
                }
                chart.requestPaint();
            }
        }
    }

    Process {
        id: applyProc
        stderr: StdioCollector {
            id: applyErr
            waitForEnd: true
        }
        onExited: code => {
            root.thresholdBusy = false;
            if (code === 0) {
                root.thresholdStart = root.pendingStart;
                root.thresholdEnd = root.pendingEnd;
                root.thresholdIsError = false;
                root.thresholdMsg = "Saved — persists across reboots";
                chart.requestPaint();
                thresholdProc.running = false;
                thresholdProc.running = true;
            } else {
                const err = String(applyErr.text || "").trim();
                root.thresholdIsError = true;
                if (err.indexOf("not found") !== -1)
                    root.thresholdMsg = "Run `update` to enable threshold switching";
                else if (err.length > 0)
                    root.thresholdMsg = err.split(/\r?\n/)[0].slice(0, 72);
                else
                    root.thresholdMsg = "Could not apply the threshold";
                // The firmware may have taken part of the change.
                thresholdProc.running = false;
                thresholdProc.running = true;
            }
        }
    }

    Connections {
        target: Theme
        function onBase0DChanged() {
            chart.requestPaint();
        }
        function onBase00Changed() {
            chart.requestPaint();
        }
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.opened
        onTriggered: {
            root.fetchHistory();
            root.fetchDetails();
        }
    }

    // ---- Reusable small UI components (flat, not nested) -----------------
    component SegBtn: Rectangle {
        id: seg
        property string label: ""
        property bool active: false
        signal clicked()

        width: segText.implicitWidth + 14
        height: 22
        radius: 5
        color: seg.active ? Theme.base0D : (segMouse.containsMouse ? Theme.base02 : "transparent")

        Text {
            textFormat: Text.PlainText
            id: segText
            anchors.centerIn: parent
            text: seg.label
            color: seg.active ? Theme.base00 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
            font.bold: seg.active
        }
        MouseArea {
            id: segMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: seg.clicked()
        }
    }

    component StepBtn: Rectangle {
        id: stp
        property string glyph: ""
        property bool enabledBtn: true
        signal clicked()

        width: 24
        height: 24
        radius: 5
        color: stpMouse.containsMouse && stp.enabledBtn ? Theme.base02 : Theme.base01
        border.width: 1
        border.color: Theme.base02
        opacity: stp.enabledBtn ? 1 : 0.4

        Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: stp.glyph
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 13
            font.bold: true
        }
        MouseArea {
            id: stpMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: stp.enabledBtn
            onClicked: stp.clicked()
        }
    }

    // ---- Header -----------------------------------------------------------
    Item {
        width: parent.width
        height: 20

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Battery"
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 15
            font.bold: true
        }

        Rectangle {
            visible: root.thresholdSupported
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: capBadge.implicitWidth + 14
            height: 20
            radius: 10
            color: Theme.base01
            border.width: 1
            border.color: Theme.base02

            Text {
                textFormat: Text.PlainText
                id: capBadge
                anchors.centerIn: parent
                text: "Limit " + (root.thresholdHasStart
                    ? (root.thresholdStart + "–" + root.thresholdEnd + "%")
                    : (root.thresholdEnd + "%"))
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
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

        // ---- Hero percentage + state + bar --------------------------------
        Item {
            width: parent.width
            height: 46

            Text {
                textFormat: Text.PlainText
                id: heroIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.batteryIcon()
                color: root.frac < 0.15 && !root.charging ? Theme.base08
                    : root.charging ? Theme.base0B : Theme.base0D
                font.family: Theme.font
                font.pixelSize: 38
            }

            Column {
                anchors.left: heroIcon.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    textFormat: Text.PlainText
                    text: Math.round(root.frac * 100) + "%"
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 24
                    font.bold: true
                }
                Text {
                    textFormat: Text.PlainText
                    text: root.stateText()
                    color: root.charging ? Theme.base0B : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 11
                }
            }

            Column {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                readonly property string est: root.dev
                    ? (root.charging ? root.duration(root.dev.timeToFull) : root.duration(root.dev.timeToEmpty))
                    : ""

                Text {
                    textFormat: Text.PlainText
                    visible: parent.est.length > 0
                    anchors.right: parent.right
                    text: parent.est
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 14
                    font.bold: true
                }
                Text {
                    textFormat: Text.PlainText
                    visible: parent.est.length > 0
                    anchors.right: parent.right
                    text: root.charging ? "until full" : "remaining"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
                Text {
                    textFormat: Text.PlainText
                    visible: parent.est.length === 0 && root.energyRate > 0.05
                    anchors.right: parent.right
                    text: root.energyRate.toFixed(1) + " W"
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                }
            }
        }

        // Level bar with threshold end tick
        Rectangle {
            width: parent.width
            height: 8
            radius: 4
            color: Theme.base02

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, root.frac))
                height: parent.height
                radius: 4
                color: root.frac < 0.15 && !root.charging ? Theme.base08
                    : root.charging ? Theme.base0B : Theme.base0D
            }

            Rectangle {
                visible: root.thresholdSupported && root.thresholdEnd < 100
                x: Math.round(parent.width * (root.thresholdEnd / 100)) - 1
                y: -2
                width: 2
                height: parent.height + 4
                radius: 1
                color: Theme.base0A
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.base02
        }

        // ---- History section ----------------------------------------------
        Column {
            width: parent.width
            spacing: 6

            Item {
                width: parent.width
                height: 24

                Rectangle {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: metricRow.implicitWidth + 4
                    height: 26
                    radius: 6
                    color: Theme.base01

                    Row {
                        id: metricRow
                        anchors.centerIn: parent
                        spacing: 2

                        SegBtn {
                            label: "Charge"
                            active: root.metric === "charge"
                            onClicked: root.metric = "charge"
                        }
                        SegBtn {
                            label: "Power"
                            active: root.metric === "rate"
                            onClicked: root.metric = "rate"
                        }
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: rangeRow.implicitWidth + 4
                    height: 26
                    radius: 6
                    color: Theme.base01

                    Row {
                        id: rangeRow
                        anchors.centerIn: parent
                        spacing: 2

                        SegBtn {
                            label: "6h"
                            active: root.timespan === 21600
                            onClicked: root.timespan = 21600
                        }
                        SegBtn {
                            label: "24h"
                            active: root.timespan === 86400
                            onClicked: root.timespan = 86400
                        }
                        SegBtn {
                            label: "7d"
                            active: root.timespan === 604800
                            onClicked: root.timespan = 604800
                        }
                    }
                }
            }

            // Readout line (hover point or summary)
            Item {
                width: parent.width
                height: 14

                Text {
                    textFormat: Text.PlainText
                    anchors.left: parent.left
                    text: {
                        if (root.hoverIndex >= 0 && root.hoverIndex < root.historyPoints.length) {
                            const p = root.historyPoints[root.hoverIndex];
                            const val = root.metric === "charge"
                                ? (Math.round(p.v) + "%")
                                : (Number(p.v).toFixed(1) + " W");
                            return root.fmtTooltipTime(p.t) + "  ·  " + val + "  ·  " + root.stateText(p.s);
                        }
                        if (root.historyPoints.length > 0) {
                            let minV = root.historyPoints[0].v;
                            let maxV = root.historyPoints[0].v;
                            for (let i = 1; i < root.historyPoints.length; i++) {
                                if (root.historyPoints[i].v < minV) minV = root.historyPoints[i].v;
                                if (root.historyPoints[i].v > maxV) maxV = root.historyPoints[i].v;
                            }
                            if (root.metric === "charge")
                                return "Range " + Math.round(minV) + "% – " + Math.round(maxV) + "%";
                            return "Peak " + Number(maxV).toFixed(1) + " W  ·  Avg " +
                                Number(root.historyPoints.reduce((a, b) => a + b.v, 0) / root.historyPoints.length).toFixed(1) + " W";
                        }
                        return root.historyLoading ? "Loading history…" : root.historyError;
                    }
                    color: root.hoverIndex >= 0 ? Theme.base05 : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }

            Rectangle {
                width: parent.width
                height: 112
                radius: 8
                color: Theme.base01
                border.width: 1
                border.color: Theme.base02
                clip: true

                Canvas {
                    id: chart
                    anchors.fill: parent
                    anchors.margins: 1

                    readonly property real padLeft: 8
                    readonly property real padRight: 34
                    readonly property real padTop: 10
                    readonly property real padBottom: 10

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);

                        const pts = root.historyPoints;
                        const plotW = Math.max(10, width - padLeft - padRight);
                        const plotH = Math.max(10, height - padTop - padBottom);

                        let yMax = 100;
                        if (root.metric === "rate") {
                            let peak = 10;
                            for (let i = 0; i < pts.length; i++) {
                                if (pts[i].v > peak)
                                    peak = pts[i].v;
                            }
                            yMax = Math.ceil(peak / 5) * 5;
                            if (yMax < 10)
                                yMax = 10;
                        }

                        // Horizontal grid lines + right-aligned axis labels
                        ctx.font = '9px \"' + Theme.font + '\"';
                        ctx.textAlign = "left";
                        ctx.textBaseline = "middle";
                        const ticks = [0, 0.5, 1];
                        for (let i = 0; i < ticks.length; i++) {
                            const f = ticks[i];
                            const y = padTop + plotH * (1 - f);
                            ctx.strokeStyle = root.rgba(Theme.base03, 0.28);
                            ctx.lineWidth = 1;
                            ctx.setLineDash([]);
                            ctx.beginPath();
                            ctx.moveTo(padLeft, Math.round(y) + 0.5);
                            ctx.lineTo(padLeft + plotW, Math.round(y) + 0.5);
                            ctx.stroke();

                            const lbl = root.metric === "charge"
                                ? (Math.round(f * 100) + "%")
                                : (Math.round(f * yMax) + "W");
                            ctx.fillStyle = root.rgba(Theme.base04, 0.85);
                            ctx.fillText(lbl, padLeft + plotW + 5, y);
                        }

                        // Charge threshold guide lines
                        if (root.metric === "charge" && root.thresholdSupported) {
                            if (root.thresholdEnd > 0 && root.thresholdEnd < 100) {
                                const ye = padTop + plotH * (1 - root.thresholdEnd / 100);
                                ctx.strokeStyle = root.rgba(Theme.base0A, 0.75);
                                ctx.lineWidth = 1;
                                ctx.setLineDash([4, 3]);
                                ctx.beginPath();
                                ctx.moveTo(padLeft, ye);
                                ctx.lineTo(padLeft + plotW, ye);
                                ctx.stroke();
                            }
                            if (root.thresholdHasStart && root.thresholdStart > 0 && root.thresholdStart < root.thresholdEnd) {
                                const ys = padTop + plotH * (1 - root.thresholdStart / 100);
                                ctx.strokeStyle = root.rgba(Theme.base0B, 0.45);
                                ctx.lineWidth = 1;
                                ctx.setLineDash([3, 4]);
                                ctx.beginPath();
                                ctx.moveTo(padLeft, ys);
                                ctx.lineTo(padLeft + plotW, ys);
                                ctx.stroke();
                            }
                            ctx.setLineDash([]);
                        }

                        if (pts.length < 2) {
                            if (!root.historyLoading && pts.length === 0) {
                                ctx.fillStyle = root.rgba(Theme.base03, 0.9);
                                ctx.textAlign = "center";
                                ctx.font = '11px \"' + Theme.font + '\"';
                                ctx.fillText(root.historyError || "No history yet", padLeft + plotW / 2, padTop + plotH / 2);
                            }
                            return;
                        }

                        const tMin = pts[0].t;
                        const tMax = Math.max(tMin + 60, pts[pts.length - 1].t);
                        const xOf = t => padLeft + ((t - tMin) / (tMax - tMin)) * plotW;
                        const yOf = v => padTop + plotH * (1 - Math.max(0, Math.min(1, v / yMax)));

                        // Translucent area fill under curve
                        const grad = ctx.createLinearGradient(0, padTop, 0, padTop + plotH);
                        const fillBase = root.metric === "charge" ? Theme.base0D : Theme.base0A;
                        grad.addColorStop(0, root.rgba(fillBase, 0.28));
                        grad.addColorStop(1, root.rgba(fillBase, 0.02));
                        ctx.fillStyle = grad;
                        ctx.beginPath();
                        ctx.moveTo(xOf(pts[0].t), padTop + plotH);
                        for (let i = 0; i < pts.length; i++)
                            ctx.lineTo(xOf(pts[i].t), yOf(pts[i].v));
                        ctx.lineTo(xOf(pts[pts.length - 1].t), padTop + plotH);
                        ctx.closePath();
                        ctx.fill();

                        // State-colored line segments
                        ctx.lineWidth = 2;
                        ctx.lineJoin = "round";
                        ctx.lineCap = "round";
                        for (let i = 1; i < pts.length; i++) {
                            const prev = pts[i - 1];
                            const cur = pts[i];
                            ctx.strokeStyle = root.rgba(root.stateColor(cur.s, cur.v), 0.95);
                            ctx.beginPath();
                            ctx.moveTo(xOf(prev.t), yOf(prev.v));
                            ctx.lineTo(xOf(cur.t), yOf(cur.v));
                            ctx.stroke();
                        }

                        // Hover crosshair + marker
                        if (root.hoverIndex >= 0 && root.hoverIndex < pts.length) {
                            const hp = pts[root.hoverIndex];
                            const hx = xOf(hp.t);
                            const hy = yOf(hp.v);
                            ctx.strokeStyle = root.rgba(Theme.base05, 0.35);
                            ctx.lineWidth = 1;
                            ctx.setLineDash([2, 2]);
                            ctx.beginPath();
                            ctx.moveTo(hx, padTop);
                            ctx.lineTo(hx, padTop + plotH);
                            ctx.stroke();
                            ctx.setLineDash([]);

                            ctx.fillStyle = root.rgba(root.stateColor(hp.s, hp.v), 1);
                            ctx.beginPath();
                            ctx.arc(hx, hy, 4, 0, Math.PI * 2);
                            ctx.fill();
                            ctx.strokeStyle = root.rgba(Theme.base00, 1);
                            ctx.lineWidth = 1.5;
                            ctx.stroke();
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onExited: {
                        root.hoverIndex = -1;
                        chart.requestPaint();
                    }
                    onPositionChanged: mouse => {
                        const pts = root.historyPoints;
                        if (pts.length === 0) {
                            root.hoverIndex = -1;
                            return;
                        }
                        const plotW = Math.max(10, chart.width - chart.padLeft - chart.padRight);
                        const rel = Math.max(0, Math.min(1, (mouse.x - chart.padLeft) / plotW));
                        const tMin = pts[0].t;
                        const tMax = Math.max(tMin + 60, pts[pts.length - 1].t);
                        const targetT = tMin + rel * (tMax - tMin);
                        let best = 0;
                        let bestDist = Math.abs(pts[0].t - targetT);
                        for (let i = 1; i < pts.length; i++) {
                            const d = Math.abs(pts[i].t - targetT);
                            if (d < bestDist) {
                                bestDist = d;
                                best = i;
                            }
                        }
                        if (best !== root.hoverIndex) {
                            root.hoverIndex = best;
                            chart.requestPaint();
                        }
                    }
                }
            }

            // Time axis labels
            Item {
                visible: root.historyPoints.length >= 2
                width: parent.width - 34
                height: 12

                Text {
                    textFormat: Text.PlainText
                    anchors.left: parent.left
                    anchors.leftMargin: 4
                    text: root.historyPoints.length >= 2 ? root.fmtAxisTime(root.historyPoints[0].t) : ""
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 9
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        if (root.historyPoints.length < 2)
                            return "";
                        const mid = (root.historyPoints[0].t + root.historyPoints[root.historyPoints.length - 1].t) / 2;
                        return root.fmtAxisTime(mid);
                    }
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 9
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.right: parent.right
                    text: root.historyPoints.length >= 2 ? root.fmtAxisTime(root.historyPoints[root.historyPoints.length - 1].t) : ""
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 9
                }
            }

            // Compact legend for Charge mode
            Row {
                visible: root.metric === "charge"
                spacing: 12

                Row {
                    spacing: 4
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 3; radius: 1.5; color: Theme.base0B }
                    Text { text: "Charging"; color: Theme.base03; font.family: Theme.font; font.pixelSize: 9 }
                }
                Row {
                    spacing: 4
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 3; radius: 1.5; color: Theme.base0D }
                    Text { text: "On battery"; color: Theme.base03; font.family: Theme.font; font.pixelSize: 9 }
                }
                Row {
                    visible: root.thresholdSupported && root.thresholdEnd < 100
                    spacing: 4
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 2; color: Theme.base0A }
                    Text { text: "Limit " + root.thresholdEnd + "%"; color: Theme.base03; font.family: Theme.font; font.pixelSize: 9 }
                }
            }
        }

        // ---- Charge Threshold controls ------------------------------------
        Rectangle {
            visible: root.thresholdSupported
            width: parent.width
            height: 1
            color: Theme.base02
        }

        Column {
            visible: root.thresholdSupported
            width: parent.width
            spacing: 8

            Item {
                width: parent.width
                height: 16

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Charge Threshold"
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.thresholdHasStart
                        ? ("Starts < " + root.pendingStart + "%  ·  Stops at " + root.pendingEnd + "%")
                        : ("Stops at " + root.pendingEnd + "%")
                    color: root.thresholdDirty ? Theme.base0A : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }

            // Preset pills
            Row {
                width: parent.width
                spacing: 6

                Repeater {
                    model: root.presets

                    Rectangle {
                        id: presetCard
                        required property var modelData
                        readonly property bool selected: (
                            (!root.thresholdHasStart || root.pendingStart === modelData.start) &&
                            root.pendingEnd === modelData.end
                        )
                        width: (parent.width - 18) / 4
                        height: 36
                        radius: 6
                        color: presetCard.selected
                            ? Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.22)
                            : (presetArea.containsMouse ? Theme.base02 : Theme.base01)
                        border.width: 1
                        border.color: presetCard.selected ? Theme.base0D : Theme.base02

                        Column {
                            anchors.centerIn: parent
                            spacing: 1

                            Text {
                                textFormat: Text.PlainText
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.thresholdHasStart ? presetCard.modelData.label : (presetCard.modelData.end + "%")
                                color: presetCard.selected ? Theme.base0D : Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 10
                                font.bold: true
                            }
                            Text {
                                textFormat: Text.PlainText
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: presetCard.modelData.hint
                                color: Theme.base03
                                font.family: Theme.font
                                font.pixelSize: 9
                            }
                        }

                        MouseArea {
                            id: presetArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.selectPreset(presetCard.modelData.start, presetCard.modelData.end)
                        }
                    }
                }
            }

            // Custom steppers + Apply button
            Item {
                width: parent.width
                height: 28

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Row {
                        visible: root.thresholdHasStart
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Start"
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                        StepBtn {
                            glyph: "−"
                            enabledBtn: !root.thresholdBusy && root.pendingStart > root.minStart
                            onClicked: root.adjustStart(-5)
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            width: 30
                            horizontalAlignment: Text.AlignHCenter
                            text: root.pendingStart + "%"
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.bold: true
                        }
                        StepBtn {
                            glyph: "+"
                            enabledBtn: !root.thresholdBusy && root.pendingStart <= root.pendingEnd - 10
                            onClicked: root.adjustStart(5)
                        }
                    }

                    Row {
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Stop"
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                        StepBtn {
                            glyph: "−"
                            enabledBtn: !root.thresholdBusy && root.pendingEnd > root.minEnd
                            onClicked: root.adjustEnd(-5)
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            width: 34
                            horizontalAlignment: Text.AlignHCenter
                            text: root.pendingEnd + "%"
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.bold: true
                        }
                        StepBtn {
                            glyph: "+"
                            enabledBtn: !root.thresholdBusy && root.pendingEnd < 100
                            onClicked: root.adjustEnd(5)
                        }
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 64
                    height: 26
                    radius: 6
                    color: root.thresholdDirty && !root.thresholdBusy
                        ? (applyArea.containsMouse ? Qt.lighter(Theme.base0D, 1.08) : Theme.base0D)
                        : Theme.base01
                    border.width: root.thresholdDirty ? 0 : 1
                    border.color: Theme.base02
                    opacity: root.thresholdDirty || root.thresholdBusy ? 1 : 0.55

                    Text {
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        text: root.thresholdBusy ? "Saving…" : "Apply"
                        color: root.thresholdDirty && !root.thresholdBusy ? Theme.base00 : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                        font.bold: true
                    }
                    MouseArea {
                        id: applyArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.thresholdDirty && !root.thresholdBusy
                        onClicked: root.applyThresholds()
                    }
                }
            }

            Text {
                textFormat: Text.PlainText
                visible: root.thresholdMsg.length > 0
                width: parent.width
                elide: Text.ElideRight
                text: root.thresholdMsg
                color: root.thresholdIsError ? Theme.base08 : Theme.base0B
                font.family: Theme.font
                font.pixelSize: 10
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.base02
        }

        // ---- Stats grid ---------------------------------------------------
        Grid {
            columns: 2
            columnSpacing: 16
            rowSpacing: 5
            width: parent.width

            Text {
                text: "Health"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                textFormat: Text.PlainText
                text: root.health > 0 ? Math.round(root.health) + "%" : "Unknown"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                text: "Capacity"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                textFormat: Text.PlainText
                text: root.dev ? Number(root.dev.energy).toFixed(1) + " / " + Number(root.dev.energyCapacity).toFixed(1) + " Wh" : ""
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                visible: root.chargeCycles >= 0
                text: "Cycles"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                textFormat: Text.PlainText
                visible: root.chargeCycles >= 0
                text: String(root.chargeCycles)
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                visible: root.voltage > 0
                text: "Voltage"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                textFormat: Text.PlainText
                visible: root.voltage > 0
                text: root.voltage.toFixed(2) + " V" + (root.energyRate > 0.05 ? ("  ·  " + root.energyRate.toFixed(1) + " W") : "")
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                visible: root.batteryModel.length > 0
                text: "Model"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                textFormat: Text.PlainText
                visible: root.batteryModel.length > 0
                text: root.batteryModel
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }
        }
    }
}
