// Screen time popup: today's active total, daily goal progress, 24-hour /
// 7-day activity chart with hover tooltips, top apps breakdown, pause toggle
// and reset action. Opens from the bar's screen time chip.
import QtQuick
import Quickshell

DetailPanel {
    id: root

    detailName: "screentime"
    panelWidth: 380

    property string mode: "today" // "today" | "week"
    property int hoverIdx: -1
    property bool confirmReset: false

    readonly property int totalSec: ScreenTimeState.todaySeconds
    readonly property int avgSec: ScreenTimeState.weekAvgSeconds
    readonly property int goalSec: ScreenTimeState.goalMinutes * 60
    readonly property bool overGoal: goalSec > 0 && totalSec > goalSec
    readonly property real goalFrac: goalSec > 0 ? Math.min(1, totalSec / goalSec) : 0
    readonly property var goalPresets: [
        { label: "4h", mins: 240 },
        { label: "6h", mins: 360 },
        { label: "8h", mins: 480 },
        { label: "10h", mins: 600 },
        { label: "Off", mins: 0 }
    ]

    function rgba(c, a) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")";
    }

    function fmtHour(h) {
        if (h === 0) return "12a";
        if (h < 12) return h + "a";
        if (h === 12) return "12p";
        return (h - 12) + "p";
    }

    function appBadgeColor(id) {
        const palette = [Theme.base0D, Theme.base0B, Theme.base0E, Theme.base0C, Theme.base0A, Theme.base09];
        let hash = 0;
        const s = String(id || "");
        for (let i = 0; i < s.length; i++)
            hash = ((hash << 5) - hash + s.charCodeAt(i)) | 0;
        return palette[Math.abs(hash) % palette.length];
    }

    onOpenedChanged: {
        if (opened) {
            root.confirmReset = false;
            root.hoverIdx = -1;
            barChart.requestPaint();
        }
    }

    onModeChanged: {
        root.hoverIdx = -1;
        barChart.requestPaint();
    }

    Connections {
        target: Theme
        function onBase0DChanged() {
            barChart.requestPaint();
        }
        function onBase00Changed() {
            barChart.requestPaint();
        }
    }

    Connections {
        target: ScreenTimeState
        function onRevisionChanged() {
            if (root.opened)
                barChart.requestPaint();
        }
    }

    Timer {
        interval: 4000
        running: root.confirmReset
        onTriggered: root.confirmReset = false
    }

    component ModeBtn: Rectangle {
        id: mbtn
        property string label: ""
        property bool active: false
        signal clicked()

        width: mLabel.implicitWidth + 14
        height: 22
        radius: 5
        color: mbtn.active ? Theme.base0D : (mMouse.containsMouse ? Theme.base02 : "transparent")

        Text {
            textFormat: Text.PlainText
            id: mLabel
            anchors.centerIn: parent
            text: mbtn.label
            color: mbtn.active ? Theme.base00 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
            font.bold: mbtn.active
        }
        MouseArea {
            id: mMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: mbtn.clicked()
        }
    }

    // ---- Header -----------------------------------------------------------
    Item {
        width: parent.width
        height: 24

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Screen Time"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    // Re-read on open and as time is counted, or it would stay
                    // on the day the shell started.
                    const _ = [root.opened, ScreenTimeState.revision];
                    return Qt.formatDateTime(new Date(), "ddd MMM d");
                }
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
        }

        Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: pauseRow.implicitWidth + 14
            height: 22
            radius: 11
            color: ScreenTimeState.paused
                ? Qt.rgba(Theme.base0A.r, Theme.base0A.g, Theme.base0A.b, 0.22)
                : (pauseArea.containsMouse ? Theme.base02 : Theme.base01)
            border.width: 1
            border.color: ScreenTimeState.paused ? Theme.base0A : Theme.base02

            Row {
                id: pauseRow
                anchors.centerIn: parent
                spacing: 4

                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: ScreenTimeState.paused ? "\u{f040a}" : "\u{f03e4}"
                    color: ScreenTimeState.paused ? Theme.base0A : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 11
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: ScreenTimeState.paused ? "Paused" : "Tracking"
                    color: ScreenTimeState.paused ? Theme.base0A : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 10
                    font.bold: ScreenTimeState.paused
                }
            }
            MouseArea {
                id: pauseArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: ScreenTimeState.togglePaused()
            }
        }
    }

    // ---- Hero total + goal bar --------------------------------------------
    Column {
        width: parent.width
        spacing: 8

        Item {
            width: parent.width
            height: 36

            Text {
                textFormat: Text.PlainText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: ScreenTimeState.formatFull(root.totalSec)
                color: root.overGoal ? Theme.base09 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 28
                font.bold: true
            }

            Column {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    textFormat: Text.PlainText
                    visible: root.avgSec > 0
                    anchors.right: parent.right
                    text: "7d avg " + ScreenTimeState.formatShort(root.avgSec)
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 11
                }
                Text {
                    textFormat: Text.PlainText
                    visible: root.goalSec > 0
                    anchors.right: parent.right
                    text: root.overGoal
                        ? ("+" + ScreenTimeState.formatShort(root.totalSec - root.goalSec) + " over goal")
                        : (ScreenTimeState.formatShort(root.goalSec - root.totalSec) + " left of goal")
                    color: root.overGoal ? Theme.base09 : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }

        // Daily goal bar
        Rectangle {
            visible: root.goalSec > 0
            width: parent.width
            height: 6
            radius: 3
            color: Theme.base02

            Rectangle {
                width: parent.width * root.goalFrac
                height: parent.height
                radius: 3
                color: root.overGoal ? Theme.base09 : Theme.base0D
            }
        }
    }

    // ---- Chart switcher + bar chart ---------------------------------------
    Column {
        width: parent.width
        spacing: 6

        Item {
            width: parent.width
            height: 26

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: modeRow.implicitWidth + 4
                height: 26
                radius: 6
                color: Theme.base01

                Row {
                    id: modeRow
                    anchors.centerIn: parent
                    spacing: 2

                    ModeBtn {
                        label: "Today"
                        active: root.mode === "today"
                        onClicked: root.mode = "today"
                    }
                    ModeBtn {
                        label: "7 Days"
                        active: root.mode === "week"
                        onClicked: root.mode = "week"
                    }
                }
            }

            Text {
                textFormat: Text.PlainText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    if (root.hoverIdx < 0)
                        return root.mode === "today" ? "By hour" : "Daily total";
                    if (root.mode === "today") {
                        const sec = ScreenTimeState.todayHourly[root.hoverIdx] || 0;
                        return root.fmtHour(root.hoverIdx) + "  ·  " + ScreenTimeState.formatFull(sec);
                    }
                    const item = ScreenTimeState.weekSeries[root.hoverIdx];
                    return item ? (item.fullDate + "  ·  " + ScreenTimeState.formatFull(item.seconds)) : "";
                }
                color: root.hoverIdx >= 0 ? Theme.base05 : Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }

        Rectangle {
            width: parent.width
            height: 104
            radius: 8
            color: Theme.base01
            border.width: 1
            border.color: Theme.base02

            Canvas {
                id: barChart
                anchors.fill: parent
                anchors.margins: 1

                readonly property real padL: 8
                readonly property real padR: 8
                readonly property real padT: 10
                readonly property real padB: 18

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);

                    const plotW = Math.max(10, width - padL - padR);
                    const plotH = Math.max(10, height - padT - padB);
                    const baseY = padT + plotH;

                    const isToday = root.mode === "today";
                    const data = isToday
                        ? ScreenTimeState.todayHourly
                        : ScreenTimeState.weekSeries.map(d => d.seconds);
                    const n = data.length;
                    if (n === 0)
                        return;

                    let maxVal = isToday ? 1800 : 3600;
                    for (let i = 0; i < n; i++) {
                        if (data[i] > maxVal)
                            maxVal = data[i];
                    }
                    if (!isToday && root.goalSec > 0 && root.goalSec > maxVal * 0.7)
                        maxVal = Math.max(maxVal, root.goalSec * 1.15);

                    // Baseline
                    ctx.strokeStyle = root.rgba(Theme.base03, 0.35);
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    ctx.moveTo(padL, Math.round(baseY) + 0.5);
                    ctx.lineTo(padL + plotW, Math.round(baseY) + 0.5);
                    ctx.stroke();

                    // Goal dashed line on 7-day chart
                    if (!isToday && root.goalSec > 0 && root.goalSec <= maxVal) {
                        const gy = baseY - (root.goalSec / maxVal) * plotH;
                        ctx.strokeStyle = root.rgba(Theme.base0A, 0.65);
                        ctx.lineWidth = 1;
                        ctx.setLineDash([4, 3]);
                        ctx.beginPath();
                        ctx.moveTo(padL, gy);
                        ctx.lineTo(padL + plotW, gy);
                        ctx.stroke();
                        ctx.setLineDash([]);
                    }

                    const slotW = plotW / n;
                    const barW = isToday ? Math.max(4, slotW - 3) : Math.max(14, slotW - 10);
                    const nowHr = new Date().getHours();

                    for (let i = 0; i < n; i++) {
                        const v = Number(data[i]) || 0;
                        const bh = v > 0 ? Math.max(3, (v / maxVal) * plotH) : 2;
                        const bx = padL + i * slotW + (slotW - barW) / 2;
                        const by = baseY - bh;

                        const hovered = i === root.hoverIdx;
                        const highlight = isToday ? (i === nowHr) : (i === n - 1);
                        const over = !isToday && root.goalSec > 0 && v > root.goalSec;

                        if (v <= 0)
                            ctx.fillStyle = root.rgba(Theme.base02, hovered ? 0.9 : 0.5);
                        else if (over)
                            ctx.fillStyle = root.rgba(Theme.base09, hovered ? 1 : 0.85);
                        else if (hovered || highlight)
                            ctx.fillStyle = root.rgba(Theme.base0D, 1);
                        else
                            ctx.fillStyle = root.rgba(Theme.base0D, 0.52);

                        const r = Math.min(3, barW / 2, bh / 2);
                        ctx.beginPath();
                        ctx.moveTo(bx + r, by);
                        ctx.lineTo(bx + barW - r, by);
                        ctx.quadraticCurveTo(bx + barW, by, bx + barW, by + r);
                        ctx.lineTo(bx + barW, baseY);
                        ctx.lineTo(bx, baseY);
                        ctx.lineTo(bx, by + r);
                        ctx.quadraticCurveTo(bx, by, bx + r, by);
                        ctx.closePath();
                        ctx.fill();
                    }

                    // X labels
                    ctx.fillStyle = root.rgba(Theme.base03, 0.95);
                    ctx.font = '9px \"' + Theme.font + '\"';
                    ctx.textAlign = "center";
                    ctx.textBaseline = "top";
                    if (isToday) {
                        const marks = [0, 6, 12, 18, 23];
                        for (let i = 0; i < marks.length; i++) {
                            const h = marks[i];
                            const cx = padL + h * slotW + slotW / 2;
                            ctx.fillText(root.fmtHour(h), cx, baseY + 4);
                        }
                    } else {
                        const series = ScreenTimeState.weekSeries;
                        for (let i = 0; i < series.length; i++) {
                            const cx = padL + i * slotW + slotW / 2;
                            ctx.fillStyle = series[i].isToday
                                ? root.rgba(Theme.base05, 0.95)
                                : root.rgba(Theme.base03, 0.95);
                            ctx.fillText(series[i].isToday ? "Today" : series[i].label, cx, baseY + 4);
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onExited: {
                    root.hoverIdx = -1;
                    barChart.requestPaint();
                }
                onPositionChanged: mouse => {
                    const n = root.mode === "today" ? 24 : 7;
                    const plotW = Math.max(10, barChart.width - barChart.padL - barChart.padR);
                    const idx = Math.floor(((mouse.x - barChart.padL) / plotW) * n);
                    const clamped = Math.max(0, Math.min(n - 1, idx));
                    if (clamped !== root.hoverIdx) {
                        root.hoverIdx = clamped;
                        barChart.requestPaint();
                    }
                }
            }
        }
    }

    // ---- Top apps ---------------------------------------------------------
    Column {
        width: parent.width
        spacing: 6

        Text {
            text: "Top Apps"
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
            font.bold: true
        }

        Text {
            visible: ScreenTimeState.topApps.length === 0
            text: "Activity will appear here as you use apps."
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 11
        }

        Column {
            visible: ScreenTimeState.topApps.length > 0
            width: parent.width
            spacing: 7

            Repeater {
                model: root.opened ? ScreenTimeState.topApps : []

                Item {
                    id: appRow
                    required property var modelData
                    readonly property int maxSec: ScreenTimeState.topApps.length > 0
                        ? Math.max(1, ScreenTimeState.topApps[0].seconds) : 1
                    width: parent.width
                    height: 28

                    // Icon or letter badge
                    Item {
                        id: iconBox
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22
                        height: 22

                        Image {
                            id: appImg
                            anchors.fill: parent
                            smooth: true
                            asynchronous: true
                            sourceSize.width: 24
                            sourceSize.height: 24
                            source: appRow.modelData.icon || ""
                            visible: status === Image.Ready
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 5
                            visible: appImg.status !== Image.Ready
                            color: Qt.rgba(
                                root.appBadgeColor(appRow.modelData.id).r,
                                root.appBadgeColor(appRow.modelData.id).g,
                                root.appBadgeColor(appRow.modelData.id).b,
                                0.24
                            )
                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: String(appRow.modelData.name || "?").charAt(0).toUpperCase()
                                color: root.appBadgeColor(appRow.modelData.id)
                                font.family: Theme.font
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }
                    }

                    Column {
                        anchors.left: iconBox.right
                        anchors.leftMargin: 9
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3

                        Item {
                            width: parent.width
                            height: 14

                            Text {
                                textFormat: Text.PlainText
                                anchors.left: parent.left
                                anchors.right: appDur.left
                                anchors.rightMargin: 8
                                elide: Text.ElideRight
                                text: appRow.modelData.name
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                            Text {
                                textFormat: Text.PlainText
                                id: appDur
                                anchors.right: parent.right
                                text: ScreenTimeState.formatShort(appRow.modelData.seconds) + "  ·  " + appRow.modelData.pct + "%"
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 10
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 4
                            radius: 2
                            color: Theme.base02

                            Rectangle {
                                width: parent.width * Math.min(1, appRow.modelData.seconds / appRow.maxSec)
                                height: parent.height
                                radius: 2
                                color: appRow.modelData.id === "__other__" ? Theme.base04 : root.appBadgeColor(appRow.modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.base02
    }

    // ---- Footer: daily goal + reset ---------------------------------------
    Item {
        width: parent.width
        height: 24

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Goal"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }

            Repeater {
                model: root.goalPresets

                Rectangle {
                    required property var modelData
                    readonly property bool selected: ScreenTimeState.goalMinutes === modelData.mins
                    width: gText.implicitWidth + 10
                    height: 20
                    radius: 4
                    color: selected
                        ? Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.22)
                        : (gMouse.containsMouse ? Theme.base02 : Theme.base01)
                    border.width: selected ? 1 : 0
                    border.color: Theme.base0D

                    Text {
                        textFormat: Text.PlainText
                        id: gText
                        anchors.centerIn: parent
                        text: modelData.label
                        color: selected ? Theme.base0D : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 9
                        font.bold: selected
                    }
                    MouseArea {
                        id: gMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: ScreenTimeState.setGoalMinutes(modelData.mins)
                    }
                }
            }
        }

        Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: resetLbl.implicitWidth + 14
            height: 22
            radius: 5
            color: root.confirmReset
                ? Theme.base08
                : (resetArea.containsMouse ? Theme.base02 : "transparent")
            border.width: 1
            border.color: root.confirmReset ? Theme.base08 : Theme.base02

            Text {
                textFormat: Text.PlainText
                id: resetLbl
                anchors.centerIn: parent
                text: root.confirmReset ? "Confirm?" : "Reset"
                color: root.confirmReset ? Theme.base00 : Theme.base04
                font.family: Theme.font
                font.pixelSize: 10
                font.bold: root.confirmReset
            }
            MouseArea {
                id: resetArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                    if (root.confirmReset) {
                        ScreenTimeState.resetToday();
                        root.confirmReset = false;
                    } else {
                        root.confirmReset = true;
                    }
                }
            }
        }
    }
}
