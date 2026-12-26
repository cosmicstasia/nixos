// Time Machine panel: one status header, the backup destination's last run
// and progress, on-demand start/stop, and the snapshot restore browser.
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

Panel {
    id: root

    property var status: ({
        ok: false, configured: false, units_installed: false,
        invalid: false, error: "", destinations: []
    })
    property bool loaded: false
    property string actionError: ""
    property bool confirmStop: false
    property bool mountActive: false
    property bool browsing: false

    readonly property var destination: Model.firstDestination(root.status)
    readonly property bool configured: root.status.configured === true
    readonly property bool invalid: root.status.invalid === true
    readonly property string configError: root.status.error || ""
    readonly property bool anyRunning: root.destination
        ? root.destination.running : false
    readonly property bool anyFailed: root.destination
        ? Model.destinationFailed(root.destination) : false

    function refresh() {
        if (statusProc.running) return;
        statusProc.running = false;
        statusProc.command = ["restic-time-machine", "status", "--json"];
        statusProc.running = true;
    }

    function runCtl(action) {
        if (ctlProc.running) return;
        root.actionError = "";
        ctlProc.running = false;
        ctlProc.command = ["restic-backup-ctl", action];
        ctlProc.running = true;
    }

    function startBackup() {
        root.confirmStop = false;
        root.runCtl("backup-now");
    }

    function stopBackup() {
        root.confirmStop = false;
        root.runCtl("stop-backup");
    }

    function unmountSnapshots() {
        root.mountActive = false;
        root.runCtl("unmount");
    }

    function startRestore() {
        // Assume mounted from here on, so closing the panel while it is still
        // mounting does not leave the snapshots mounted for good.
        root.mountActive = true;
        root.actionError = "";
        root.browsing = true;
    }

    onOpenedChanged: {
        if (root.opened) {
            root.actionError = "";
            root.browsing = false;
            root.confirmStop = false;
            root.refresh();
        } else {
            root.browsing = false;
            root.confirmStop = false;
        }
    }

    Timer {
        id: pollTimer
        interval: root.anyRunning ? 2000 : 30000
        running: root.opened
        repeat: true
        onTriggered: root.refresh()
    }

    // Nothing browses the snapshots once the panel has been closed a while.
    Timer {
        interval: 5 * 60 * 1000
        running: !root.opened && root.mountActive && !browser.restoreBusy
        onTriggered: root.unmountSnapshots()
    }

    Timer {
        id: kickTimer
        interval: 300
        repeat: false
        onTriggered: root.refresh()
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            id: statusOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.loaded = true;
            if (code !== 0) return;
            root.status = Model.parseStatus(String(statusOut.text || ""));
            var destination = Model.firstDestination(root.status);
            if (!root.browsing)
                root.mountActive = destination ? destination.mount_active === true : false;
        }
    }

    Process {
        id: ctlProc
        onExited: function(code) {
            if (code !== 0)
                root.actionError = "Could not run restic-backup-ctl";
            kickTimer.restart();
        }
    }

    BarPopover {
        id: overlay
        shown: root.opened
        title: "Time Machine"
        cardWidth: root.browsing ? 470 : 360
        popoverName: "time-machine-popover"
        anchorItem: Ui.popoverOwner === root.pluginId ? Ui.popoverAnchor : null
        onDismissed: root.close()

        Column {
            width: parent.width
            spacing: 8
            visible: !root.browsing

            Text {
                width: parent.width
                bottomPadding: 2
                text: {
                    if (root.invalid) return "There is a problem with the backup configuration";
                    if (!root.configured) return "No backups are set up yet";
                    if (root.anyRunning) return "Backing up";
                    if (root.anyFailed) return "A backup failed";
                    return "Backups";
                }
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: (root.anyFailed || root.invalid) ? Theme.base08 : Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                width: parent.width
                visible: root.invalid || (!root.configured && root.loaded)
                text: root.invalid
                    ? root.configError
                    : (root.configured ? "" : "No Restic backup unit is configured on this host.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.invalid ? Theme.base08 : Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                width: parent.width
                visible: !root.loaded && root.status.destinations.length === 0
                text: "Checking backup status…"
                textFormat: Text.PlainText
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }

            Column {
                width: parent.width
                spacing: 6
                visible: root.status.destinations.length > 0

                Repeater {
                    model: root.status.destinations

                    Column {
                        required property var modelData
                        width: parent.width
                        spacing: 1

                        Item {
                            width: parent.width
                            height: 18

                            Text {
                                anchors.left: parent.left
                                anchors.right: stateText.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: Model.destinationLabel(modelData)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 12
                            }

                            Text {
                                id: stateText
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: Model.destinationState(modelData)
                                textFormat: Text.PlainText
                                color: Model.destinationFailed(modelData)
                                    ? Theme.base08 : Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                        }

                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: Model.destinationDetail(modelData)
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Model.destinationFailed(modelData)
                                ? Theme.base04 : Theme.base03
                            font.family: Theme.font
                            font.pixelSize: 10
                        }

                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: Model.destinationFailureReason(modelData)
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Theme.base08
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                visible: root.anyRunning
                height: visible ? 3 : 0
                radius: height / 2
                color: Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.15)

                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    color: Theme.base0D
                    width: {
                        if (!root.destination || !root.destination.progress) return 0;
                        var progress = root.destination.progress;
                        if (progress.phase === "finish") return parent.width;
                        if (progress.percent === null) return 0;
                        return Math.max(0, Math.min(1, Number(progress.percent))) * parent.width;
                    }
                    Behavior on width { NumberAnimation { duration: 300 } }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.12)
            }

            MenuRow {
                width: parent.width
                visible: root.configured && root.status.units_installed
                label: root.anyRunning ? "Stop This Backup" : "Back Up Now"
                destructive: root.anyRunning
                onClicked: {
                    if (root.anyRunning) root.confirmStop = true;
                    else root.startBackup();
                }
            }

            ConfirmPrompt {
                id: stopConfirm
                width: parent.width
                opened: root.confirmStop
                message: "Stop this backup? Nothing is lost, but no snapshot is created for this run."
                confirmText: "Stop"
                cancelText: "Keep running"
                destructive: true
                onConfirmed: {
                    root.stopBackup();
                    Qt.callLater(overlay.refocus);
                }
                onCanceled: {
                    root.confirmStop = false;
                    Qt.callLater(overlay.refocus);
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                visible: root.configured
                color: Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.12)
            }

            MenuRow {
                width: parent.width
                visible: root.configured
                label: "Restore Files…"
                onClicked: root.startRestore()
            }

            MenuRow {
                width: parent.width
                visible: root.configured && root.mountActive
                label: "Unmount Snapshots"
                onClicked: root.unmountSnapshots()
            }

            Text {
                width: parent.width
                visible: text !== ""
                text: root.actionError
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Theme.base08
                font.family: Theme.font
                font.pixelSize: 10
            }

            Text {
                width: parent.width
                visible: root.configured && root.destination !== null
                    && root.destination.next_run !== "" && !root.anyRunning
                text: root.configured && root.destination && root.destination.next_run !== ""
                    ? "Next backup: " + Model.menuDate(root.destination.next_run) : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }

        Item {
            width: parent.width
            visible: root.browsing
            implicitHeight: root.browsing ? browser.implicitHeight : 0
            height: implicitHeight

            RestoreBrowser {
                id: browser
                visible: root.browsing
                onBack: {
                    root.browsing = false;
                    Qt.callLater(overlay.refocus);
                }
                onMountActiveChanged: function(active) {
                    root.mountActive = active;
                    root.refresh();
                }
            }
        }
    }
}
