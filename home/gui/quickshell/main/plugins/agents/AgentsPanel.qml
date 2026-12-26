// AI agent usage and limits panel: reads the JSON report from `agent-usage`
// (Claude Code, Codex, OpenCode, OpenRouter), shows rate-limit meters, token
// usage, spend and balances, and fails soft with "not configured"/"no data".
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

Panel {
    id: root

    property var report: ({ schemaVersion: 1, generatedAt: "", generatedAtMs: 0, providers: [] })
    property bool loading: false
    property string errorText: ""
    property double nowMs: Date.now()
    property bool refreshQueued: false

    readonly property int refreshIntervalSec: Math.max(30,
        Number(root.setting("refreshIntervalSec", 900)) || 900)
    readonly property var providers: root.report && Array.isArray(root.report.providers)
        ? root.report.providers : []
    readonly property bool anyData: Model.hasData(root.report)
    readonly property string updatedLabel: {
        if (root.loading) return "Refreshing…";
        const stamp = root.report ? root.report.generatedAtMs : 0;
        if (!stamp) return root.anyData ? "" : "No report yet";
        return "Updated " + Qt.formatDateTime(new Date(stamp), "h:mm AP");
    }

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function limitColor(percent) {
        if (percent >= 90) return Theme.base08;
        if (percent >= 75) return Theme.base0A;
        return Theme.base0D;
    }

    function refresh(arg) {
        if (collectorProc.running) {
            root.refreshQueued = true;
            return "busy";
        }
        root.refreshQueued = false;
        root.loading = true;
        root.errorText = "";
        collectorProc.command = ["agent-usage"];
        collectorProc.running = true;
        return "ok";
    }

    function tick() {
        root.nowMs = Date.now();
    }

    function applyReport(raw, code) {
        const parsed = Model.parseReport(raw);
        root.loading = false;
        if (parsed.providers.length === 0 && code !== 0) {
            root.errorText = "Could not run the agent usage collector";
            return;
        }
        if (parsed.providers.length === 0) {
            root.errorText = "Agent usage report is empty";
            return;
        }
        root.report = parsed;
        root.errorText = "";
        root.tick();
        if (root.refreshQueued) {
            root.refreshQueued = false;
            Qt.callLater(root.refresh);
        }
    }

    onOpenedChanged: {
        if (root.opened) {
            root.tick();
            root.refresh();
        }
    }

    Component.onCompleted: {
        root.tick();
        if (root.opened)
            root.refresh();
    }

    Process {
        id: collectorProc
        stdout: StdioCollector {
            id: collectorOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.applyReport(String(collectorOut.text || ""), code);
        }
    }

    Timer {
        interval: 30000
        running: root.opened
        repeat: true
        onTriggered: root.tick()
    }

    Timer {
        interval: root.refreshIntervalSec * 1000
        running: root.opened
        repeat: true
        onTriggered: root.refresh()
    }

    BarPopover {
        shown: root.opened
        title: "AI agent usage & limits"
        cardWidth: 780
        popoverName: "ai-agent-usage-popover"
        anchorItem: Ui.popoverOwner === root.pluginId ? Ui.popoverAnchor : null
        onDismissed: root.close()

        Column {
            width: parent.width
            spacing: 10

            Row {
                width: parent.width
                spacing: 8

                Text {
                    textFormat: Text.PlainText
                    id: updatedLabelText
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.updatedLabel
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 10
                }
                Item {
                    width: Math.max(0, parent.width - updatedLabelText.implicitWidth - refreshButton.width - 16)
                    height: 1
                }
                PillButton {
                    id: refreshButton
                    label: root.loading ? "…" : "Refresh"
                    enabled: !root.loading
                    onClicked: root.refresh()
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

            Flickable {
                id: cardFlick
                width: parent.width
                height: Math.min(cardColumn.implicitHeight, 560)
                contentWidth: width
                contentHeight: cardColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: cardColumn
                    width: cardFlick.width
                    spacing: 8

                    Repeater {
                        model: root.providers

                        ProviderCard {
                            required property var modelData
                            provider: modelData
                            nowMs: root.nowMs
                            limitColorFn: root.limitColor
                        }
                    }
                }
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Local usage is read from Claude Code, Codex and OpenCode files without uploading transcripts. Provider limits require an existing local sign-in or API key and are never shown or stored in the shell."
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 9
            }
        }
    }

    component PillButton: Rectangle {
        id: button
        property string label: ""
        signal clicked
        height: 26
        radius: 5
        opacity: enabled ? 1 : 0.5
        implicitWidth: buttonLabel.implicitWidth + 18
        color: buttonArea.containsMouse ? Theme.base02 : Theme.base01
        border.width: 1
        border.color: Theme.base02

        Text {
            textFormat: Text.PlainText
            id: buttonLabel
            anchors.centerIn: parent
            text: button.label
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 10
        }
        MouseArea {
            id: buttonArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: button.enabled
            onClicked: button.clicked()
        }
    }

    component StatBlock: Column {
        property string label: ""
        property string value: ""
        spacing: 1
        Text {
            textFormat: Text.PlainText
            text: label.toUpperCase()
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 8
            font.bold: true
            font.letterSpacing: 1
        }
        Text {
            textFormat: Text.PlainText
            text: value
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
            font.bold: true
        }
    }

    component ProviderCard: Rectangle {
        id: card

        property var provider: null
        property double nowMs: 0
        property var limitColorFn: null

        readonly property bool ok: card.provider !== null && card.provider.status === "ok"
        // Not Array.isArray: that is false for lists that came through a model.
        readonly property var limits: card.provider && card.provider.limits
            ? card.provider.limits : []
        readonly property var usage: card.provider && card.provider.usage
            ? card.provider.usage : ({ todayTokens: 0, weekTokens: 0, monthTokens: 0, totalTokens: 0 })
        readonly property var spend: card.provider && card.provider.spend
            ? card.provider.spend : ({ todayUsd: 0, monthUsd: 0, totalUsd: 0, estimated: false })
        readonly property var balance: card.provider ? card.provider.balance : null
        readonly property color statusColor: {
            if (!card.provider) return Theme.base03;
            if (card.provider.status === "ok") return Theme.base0B;
            if (card.provider.status === "error") return Theme.base08;
            return Theme.base03;
        }

        width: parent ? parent.width : 0
        height: cardColumn.implicitHeight + 24
        radius: 8
        color: Theme.base01
        border.width: 1
        border.color: Theme.base02

        Column {
            id: cardColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            Item {
                width: parent.width
                height: 22

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.provider ? card.provider.name : ""
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Rectangle {
                        visible: card.provider !== null && card.provider.plan.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: planText.implicitWidth + 12
                        height: 18
                        radius: 4
                        color: Theme.base02
                        Text {
                            textFormat: Text.PlainText
                            id: planText
                            anchors.centerIn: parent
                            text: card.provider ? card.provider.plan : ""
                            color: Theme.base0D
                            font.family: Theme.font
                            font.pixelSize: 9
                            font.bold: true
                        }
                    }
                }

                Text {
                    textFormat: Text.PlainText
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.provider ? Model.statusText(card.provider) : ""
                    color: card.statusColor
                    font.family: Theme.font
                    font.pixelSize: 10
                    font.bold: true
                }
            }

            Text {
                textFormat: Text.PlainText
                visible: card.provider !== null && card.provider.message.length > 0
                width: parent.width
                wrapMode: Text.WordWrap
                text: card.provider ? card.provider.message : ""
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 10
            }

            // ---- rate limit meters -----------------------------------
            Column {
                visible: card.limits.length > 0
                width: parent.width
                spacing: 7

                Repeater {
                    model: card.limits

                    Column {
                        required property var modelData
                        width: parent.width
                        spacing: 3

                        Item {
                            width: parent.width
                            height: 16

                            Text {
                                textFormat: Text.PlainText
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 10
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Text {
                                    textFormat: Text.PlainText
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Math.round(modelData.percent) + "%"
                                    color: card.limitColorFn ? card.limitColorFn(modelData.percent) : Theme.base0D
                                    font.family: Theme.font
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                                Text {
                                    textFormat: Text.PlainText
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: Model.formatReset(modelData.resetsAt, card.nowMs).length > 0
                                    text: Model.formatReset(modelData.resetsAt, card.nowMs)
                                    color: Theme.base04
                                    font.family: Theme.font
                                    font.pixelSize: 9
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 6
                            radius: 3
                            color: Theme.base02

                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(1, modelData.percent / 100))
                                height: parent.height
                                radius: 3
                                color: card.limitColorFn ? card.limitColorFn(modelData.percent) : Theme.base0D
                            }
                        }
                    }
                }
            }

            // ---- token usage -----------------------------------------
            Row {
                visible: card.usage.totalTokens > 0
                width: parent.width
                spacing: 26

                StatBlock {
                    label: "Today"
                    value: Model.formatTokens(card.usage.todayTokens)
                }
                StatBlock {
                    label: "7 days"
                    value: Model.formatTokens(card.usage.weekTokens)
                }
                StatBlock {
                    label: "30 days"
                    value: Model.formatTokens(card.usage.monthTokens)
                }
                StatBlock {
                    label: "Total"
                    value: Model.formatTokens(card.usage.totalTokens)
                }
            }

            // ---- spend / balance -------------------------------------
            Row {
                visible: card.spend.totalUsd > 0 || card.spend.monthUsd > 0
                    || card.spend.todayUsd > 0 || card.balance !== null
                width: parent.width
                spacing: 26

                StatBlock {
                    visible: card.spend.totalUsd > 0 || card.spend.monthUsd > 0 || card.spend.todayUsd > 0
                    label: "Spend today" + (card.spend.estimated ? " (est.)" : "")
                    value: Model.formatUsd(card.spend.todayUsd)
                }
                StatBlock {
                    visible: card.spend.totalUsd > 0 || card.spend.monthUsd > 0 || card.spend.todayUsd > 0
                    label: "30 days"
                    value: Model.formatUsd(card.spend.monthUsd)
                }
                StatBlock {
                    visible: card.spend.totalUsd > 0 || card.spend.monthUsd > 0 || card.spend.todayUsd > 0
                    label: "All time"
                    value: Model.formatUsd(card.spend.totalUsd)
                }
                StatBlock {
                    visible: card.balance !== null
                    label: card.balance ? card.balance.label : "Balance"
                    value: card.balance ? Model.formatUsd(card.balance.amount) : ""
                }
            }

            Text {
                visible: card.provider !== null && card.provider.status === "ok"
                    && card.limits.length === 0 && card.usage.totalTokens === 0
                    && card.spend.totalUsd === 0 && card.balance === null
                width: parent.width
                text: "No usage data yet"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
    }
}
