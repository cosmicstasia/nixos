// AirPods popup: per-bud and case battery, listening modes, adaptive noise,
// Conversation Awareness, One-Bud ANC and ear detection.
import QtQuick
import Quickshell

DetailPanel {
    id: root

    detailName: "pods"
    panelWidth: 380
    keyHandler: event => handleKey(event)

    readonly property bool adaptiveVisible: PodsState.hasAirPods
        && PodsState.supportsAdaptive && PodsState.noiseMode === 3
    readonly property bool earVisible: PodsState.hasAirPods && PodsState.modelInt > 0
    readonly property string subtitle: PodsState.micCue !== ""
        ? PodsState.micCue
        : PodsState.hasAirPods
            ? (PodsState.noiseMode >= 0 ? "Connected · " + PodsState.noiseModeName : "Connected")
            : "Not connected"

    onOpenedChanged: if (opened)
        PodsState.refresh()

    Connections {
        target: PodsState
        function onAvailableChanged() {
            if (!PodsState.available && Ui.detail === "pods")
                Ui.detail = "";
        }
    }

    function modeLabel(mode) {
        if (mode === 0)
            return "Off";
        if (mode === 1)
            return "Noise Cancellation";
        if (mode === 2)
            return "Transparency";
        if (mode === 3)
            return "Adaptive";
        return "Unknown";
    }

    function handleKey(event) {
        if (event.key === Qt.Key_R) {
            PodsState.refresh();
            return true;
        }
        if (!PodsState.hasAirPods)
            return false;
        const key = event.key;
        if (key === Qt.Key_O) {
            PodsState.setNoiseMode(0);
            return true;
        }
        if (key === Qt.Key_T) {
            PodsState.setNoiseMode(2);
            return true;
        }
        if (key === Qt.Key_A) {
            PodsState.setNoiseMode(3);
            return true;
        }
        if (key === Qt.Key_N) {
            PodsState.setNoiseMode(1);
            return true;
        }
        if (key === Qt.Key_C && PodsState.supportsConversationalAwareness) {
            PodsState.setConversationalAwareness(!PodsState.conversationalAwareness);
            return true;
        }
        if (key === Qt.Key_B && PodsState.supportsOneBudANC) {
            PodsState.setOneBudANC(!PodsState.oneBudANC);
            return true;
        }
        if (key === Qt.Key_E && earVisible) {
            PodsState.cycleEarDetection();
            return true;
        }
        if (adaptiveVisible && (key === Qt.Key_Left || key === Qt.Key_Right)) {
            PodsState.setAdaptiveNoiseLevel(
                PodsState.adaptiveNoiseLevel + (key === Qt.Key_Right ? 5 : -5));
            return true;
        }
        return false;
    }

    component SectionTitle: Text {
        textFormat: Text.PlainText
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 1.0
    }

    component BatteryRow: Item {
        id: batteryRow

        property string label: ""
        property string meta: ""
        property int level: -1
        property bool charging: false
        property bool inEar: false
        readonly property bool low: level !== -1 && level <= 20 && !charging
        readonly property string detail: {
            const parts = [];
            if (charging)
                parts.push("Charging");
            if (inEar)
                parts.push("In ear");
            if (meta !== "")
                parts.push(meta);
            return parts.join(" · ");
        }

        width: parent.width
        height: 32

        Text {
            textFormat: Text.PlainText
            id: bLabel
            anchors.left: parent.left
            anchors.top: parent.top
            text: batteryRow.label
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
            font.bold: true
        }
        Text {
            textFormat: Text.PlainText
            anchors.left: bLabel.right
            anchors.leftMargin: 10
            anchors.right: bPct.left
            anchors.rightMargin: 8
            anchors.top: bLabel.top
            elide: Text.ElideRight
            text: batteryRow.detail
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 11
        }
        Row {
            id: bPct
            anchors.right: parent.right
            anchors.top: bLabel.top
            spacing: 4

            Text {
                visible: batteryRow.charging
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0084}"
                color: Theme.base0B
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                text: batteryRow.level < 0 ? "—" : batteryRow.level + "%"
                color: batteryRow.low ? Theme.base08 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
                font.bold: batteryRow.low
            }
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 3
            radius: 2
            color: Theme.base02

            Rectangle {
                width: batteryRow.level < 0 ? 0 : Math.max(0, Math.min(100, batteryRow.level)) / 100 * parent.width
                height: parent.height
                radius: 2
                color: batteryRow.low ? Theme.base08 : Theme.base0D
            }
        }
    }

    component ToggleRow: Item {
        id: toggleRow

        property string label: ""
        property string caption: ""
        property bool checked: false
        signal toggled()

        width: parent.width
        height: caption === "" ? 26 : 36

        Column {
            anchors.left: parent.left
            anchors.right: switchBox.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                text: toggleRow.label
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
            }
            Text {
                textFormat: Text.PlainText
                visible: toggleRow.caption !== ""
                width: parent.width
                elide: Text.ElideRight
                text: toggleRow.caption
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
        Rectangle {
            id: switchBox
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 42
            height: 22
            radius: 11
            color: toggleRow.checked ? Theme.base0D : Theme.base02

            Rectangle {
                x: toggleRow.checked ? 22 : 2
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: Theme.base05
            }
        }
        MouseArea {
            id: toggleMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: toggleRow.toggled()
        }
    }

    // ---- header -----------------------------------------------------------
    Item {
        width: parent.width
        height: 34

        PodsIcon {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            iconSize: 28
            color: PodsState.hasAirPods ? Theme.base05 : Theme.base03
            variant: PodsState.variant
        }
        Column {
            anchors.left: parent.left
            anchors.leftMargin: 40
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                text: PodsState.displayName
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                text: root.subtitle
                color: PodsState.micCue !== "" ? Theme.base0D : Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }
        }
    }

    Text {
        textFormat: Text.PlainText
        visible: PodsState.actionStatus !== "" || (PodsState.lastError !== "" && PodsState.daemonReachable)
        width: parent.width
        wrapMode: Text.WordWrap
        text: PodsState.actionStatus !== "" ? PodsState.actionStatus : PodsState.lastError
        color: Theme.base08
        font.family: Theme.font
        font.pixelSize: 11
    }

    // ---- battery ----------------------------------------------------------
    Column {
        visible: PodsState.hasBattery
        width: parent.width
        spacing: 6

        SectionTitle { text: "BATTERY" }

        Column {
            width: parent.width
            spacing: 6

            BatteryRow {
                visible: PodsState.isHeadset
                label: "Headphones"
                level: PodsState.headsetBattery.level
                charging: PodsState.headsetBattery.charging
            }
            BatteryRow {
                visible: !PodsState.isHeadset
                label: "Left"
                level: PodsState.leftPod.level
                charging: PodsState.leftPod.charging
                inEar: PodsState.leftPod.inEar
            }
            BatteryRow {
                visible: !PodsState.isHeadset
                label: "Right"
                level: PodsState.rightPod.level
                charging: PodsState.rightPod.charging
                inEar: PodsState.rightPod.inEar
            }
            BatteryRow {
                visible: !PodsState.isHeadset
                label: "Case"
                meta: PodsState.lidLabel
                level: PodsState.caseBattery.level
                charging: PodsState.caseBattery.charging
            }
        }
    }

    // ---- listening mode ---------------------------------------------------
    Column {
        visible: PodsState.hasAirPods && PodsState.modes.length > 0
        width: parent.width
        spacing: 6

        SectionTitle { text: "LISTENING MODE" }

        Grid {
            id: modeGrid
            width: parent.width
            columns: 2
            columnSpacing: 6
            rowSpacing: 6
            height: Math.max(0, Math.ceil(PodsState.modes.length / 2) * 36 - 6)

            Repeater {
                model: PodsState.modes

                Rectangle {
                    id: modeButton
                    required property int modelData
                    readonly property bool selected: PodsState.noiseMode === modelData

                    width: (modeGrid.width - modeGrid.columnSpacing) / 2
                    height: 30
                    radius: 5
                    color: selected ? Theme.base0D : modeMouse.containsMouse ? Theme.base02 : Theme.base01
                    border.width: selected ? 0 : 1
                    border.color: Theme.base02

                    Row {
                        anchors.centerIn: parent
                        spacing: 6

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8
                            height: 8
                            radius: 4
                            color: "transparent"
                            border.width: 1
                            border.color: modeButton.selected ? Theme.base00 : Theme.base04

                            Rectangle {
                                visible: modeButton.selected
                                anchors.centerIn: parent
                                width: 4
                                height: 4
                                radius: 2
                                color: Theme.base00
                            }
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.modeLabel(modeButton.modelData)
                            color: modeButton.selected ? Theme.base00 : Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.bold: modeButton.selected
                        }
                    }
                    MouseArea {
                        id: modeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: PodsState.setNoiseMode(modeButton.modelData)
                    }
                }
            }
        }
    }

    // ---- adaptive noise ---------------------------------------------------
    Item {
        visible: root.adaptiveVisible
        width: parent.width
        height: 38

        Text {
            id: adaptiveLabel
            anchors.left: parent.left
            anchors.top: parent.top
            text: "Adaptive noise"
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
        }
        Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            anchors.top: parent.top
            text: PodsState.adaptiveNoiseLevel + "%"
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 11
        }
        Rectangle {
            id: noiseTrack
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            height: 6
            radius: 3
            color: Theme.base02

            Rectangle {
                width: Math.max(0, Math.min(100, PodsState.adaptiveNoiseLevel)) / 100 * parent.width
                height: parent.height
                radius: 3
                color: Theme.base0D
            }
        }
        Rectangle {
            width: 14
            height: 14
            radius: 7
            color: Theme.base05
            border.width: 2
            border.color: Theme.base0D
            x: Math.max(0, Math.min(100, PodsState.adaptiveNoiseLevel)) / 100 * (noiseTrack.width - width)
            y: noiseTrack.y + (noiseTrack.height - height) / 2
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            function setLevel(mx) {
                if (noiseTrack.width <= 0)
                    return;
                const frac = Math.max(0, Math.min(1, mx / noiseTrack.width));
                PodsState.setAdaptiveNoiseLevel(Math.round(frac * 20) * 5);
            }
            onPressed: mouse => setLevel(mouse.x)
            onPositionChanged: mouse => {
                if (pressed)
                    setLevel(mouse.x);
            }
        }
    }

    // ---- features ---------------------------------------------------------
    Column {
        visible: PodsState.hasAirPods
            && (PodsState.supportsConversationalAwareness || PodsState.supportsOneBudANC)
        width: parent.width
        spacing: 0

        ToggleRow {
            visible: PodsState.supportsConversationalAwareness
            label: "Conversation Awareness"
            caption: "Lower volume when you start talking"
            checked: PodsState.conversationalAwareness
            onToggled: PodsState.setConversationalAwareness(!PodsState.conversationalAwareness)
        }
        ToggleRow {
            visible: PodsState.supportsOneBudANC
            label: "One-Bud ANC"
            caption: "Keep noise cancellation on with one pod in"
            checked: PodsState.oneBudANC
            onToggled: PodsState.setOneBudANC(!PodsState.oneBudANC)
        }
    }

    // ---- ear detection ----------------------------------------------------
    Column {
        visible: root.earVisible
        width: parent.width
        spacing: 6

        SectionTitle { text: "EAR DETECTION" }

        Column {
            width: parent.width
            spacing: 4

            Repeater {
                model: PodsState.earChoices

                Rectangle {
                    id: earRow
                    required property var modelData
                    readonly property bool selected: modelData.covers.indexOf(PodsState.earDetectionBehavior) >= 0

                    width: parent.width
                    height: 28
                    radius: 5
                    color: selected ? Theme.base01 : earMouse.containsMouse ? Theme.base01 : "transparent"
                    border.width: selected ? 1 : 0
                    border.color: Theme.base0D

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 10
                            height: 10
                            radius: 5
                            color: "transparent"
                            border.width: 1
                            border.color: earRow.selected ? Theme.base0D : Theme.base04

                            Rectangle {
                                visible: earRow.selected
                                anchors.centerIn: parent
                                width: 6
                                height: 6
                                radius: 3
                                color: Theme.base0D
                            }
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            text: earRow.modelData.label
                            color: earRow.selected ? Theme.base05 : Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 12
                        }
                    }
                    MouseArea {
                        id: earMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: PodsState.setEarDetectionBehavior(earRow.modelData.sets)
                    }
                }
            }
        }
    }

    Text {
        visible: PodsState.hasAirPods
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Keys: o t a n modes · c conversation · b one-bud · e ear"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 10
    }
}
