// Clipboard history overlay backed by cliphist. Lists entries, decodes image
// entries into a cache for thumbnails and large previews, filters out entries
// matching a sensitive clipboard (x-kde-passwordManagerHint), copies with the
// right image MIME type, and supports per-entry delete plus confirmed clear-all.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../Ui"
import "../.."

Panel {
    id: root

    property var entries: []
    property int selectedIndex: 0
    property int previewSeq: 0
    property string previewTargetId: ""
    property string previewKind: ""
    property string previewText: ""
    property string previewImage: ""
    property bool previewLoading: false
    property bool loading: false
    property bool clearConfirmOpen: false
    property bool reloadPending: false
    property int reloadIndex: -1
    property string statusText: ""

    readonly property var selectedEntry: root.entries.length > 0
        && root.selectedIndex >= 0 && root.selectedIndex < root.entries.length
        ? root.entries[root.selectedIndex]
        : null

    function fileUrl(path) {
        return "file://" + encodeURI(String(path || ""));
    }

    function focusKeys() {
        Qt.callLater(function() { keyCatcher.forceActiveFocus(); });
    }

    function prepare() {
        root.clearConfirmOpen = false;
        root.statusText = "";
        root.reloadIndex = 0;
        root.selectedIndex = 0;
        root.entries = [];
        root.previewSeq++;
        root.previewTargetId = "";
        root.previewKind = "";
        root.previewText = "";
        root.previewImage = "";
        root.previewLoading = false;
        root.reload();
        root.focusKeys();
    }

    function reload(index) {
        if (index !== undefined)
            root.reloadIndex = index;
        if (listProc.running) {
            root.reloadPending = true;
            return;
        }
        root.loading = root.entries.length === 0;
        listProc.command = ["clipboard-ctl", "list"];
        listProc.running = true;
    }

    function applyList(raw) {
        let parsed = [];
        try { parsed = JSON.parse(String(raw || "[]")); } catch (e) { parsed = []; }
        if (!Array.isArray(parsed))
            parsed = [];
        root.entries = parsed;
        root.loading = false;
        if (parsed.length === 0) {
            root.selectedIndex = 0;
        } else if (root.reloadIndex >= 0) {
            root.selectedIndex = Math.max(0, Math.min(root.reloadIndex, parsed.length - 1));
        } else {
            root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, parsed.length - 1));
        }
        root.reloadIndex = -1;
        root.refreshPreview();
        root.focusKeys();
    }

    function startPreview(entry, seq) {
        previewProc.seq = seq;
        previewProc.command = [
            "clipboard-ctl",
            entry.kind === "image" ? "preview" : "text",
            String(entry.id)
        ];
        previewProc.running = true;
    }

    function refreshPreview() {
        const entry = root.selectedEntry;
        const seq = ++root.previewSeq;
        if (!entry) {
            if (previewProc.running) {
                previewProc.expectedStop = true;
                previewProc.running = false;
            }
            root.previewTargetId = "";
            root.previewKind = "";
            root.previewText = "";
            root.previewImage = "";
            root.previewLoading = false;
            return;
        }
        root.previewTargetId = String(entry.id);
        root.previewKind = entry.kind;
        root.previewText = "";
        root.previewImage = "";
        root.previewLoading = true;
        if (previewProc.running) {
            previewProc.expectedStop = true;
            previewProc.pendingStart = true;
            previewProc.running = false;
            return;
        }
        root.startPreview(entry, seq);
    }

    function moveSelection(delta) {
        if (root.entries.length === 0)
            return;
        const count = root.entries.length;
        root.selectedIndex = (root.selectedIndex + delta + count) % count;
        listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function selectAbsolute(index) {
        if (root.entries.length === 0)
            return;
        root.selectedIndex = Math.max(0, Math.min(index, root.entries.length - 1));
        listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }

    function copySelected() {
        const entry = root.selectedEntry;
        if (!entry || copyProc.running)
            return;
        root.statusText = "";
        copyProc.command = ["clipboard-ctl", "copy", String(entry.id)];
        copyProc.running = true;
    }

    function deleteSelected() {
        const entry = root.selectedEntry;
        if (!entry || deleteProc.running)
            return;
        deleteProc.command = ["clipboard-ctl", "delete", String(entry.id)];
        deleteProc.running = true;
    }

    function requestClear() {
        if (root.entries.length === 0)
            return;
        root.clearConfirmOpen = true;
        root.focusKeys();
    }

    function cancelClear() {
        root.clearConfirmOpen = false;
        root.focusKeys();
    }

    function confirmClear() {
        if (clearProc.running)
            return;
        root.clearConfirmOpen = false;
        clearProc.running = true;
    }

    onSelectedIndexChanged: {
        root.statusText = "";
        root.refreshPreview();
    }

    OverlayWindow {
        id: overlay
        shown: root.opened
        title: "Clipboard"
        cardWidth: 860
        onDismissed: root.close()
        onShownChanged: {
            if (shown) {
                root.prepare();
            } else {
                root.clearConfirmOpen = false;
                root.statusText = "";
            }
        }

        Item {
            id: keyCatcher
            width: 828
            height: 474
            focus: true

            Keys.onPressed: function(event) {
                if (root.clearConfirmOpen) {
                    if (event.key === Qt.Key_Escape || event.key === Qt.Key_N) {
                        root.cancelClear();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Y) {
                        root.confirmClear();
                        event.accepted = true;
                    }
                    return;
                }
                if (event.key === Qt.Key_Escape) {
                    root.close();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up) {
                    root.moveSelection(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Down) {
                    root.moveSelection(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageUp) {
                    root.selectAbsolute(root.selectedIndex - 6);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageDown) {
                    root.selectAbsolute(root.selectedIndex + 6);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Home) {
                    root.selectAbsolute(0);
                    event.accepted = true;
                } else if (event.key === Qt.Key_End) {
                    root.selectAbsolute(root.entries.length - 1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.copySelected();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Delete) {
                    if (event.modifiers & Qt.ShiftModifier)
                        root.requestClear();
                    else
                        root.deleteSelected();
                    event.accepted = true;
                }
            }

            Row {
                id: mainRow
                width: parent.width
                height: 440
                spacing: 12

                // ---- entry list ------------------------------------------
                Rectangle {
                    width: 320
                    height: parent.height
                    radius: 6
                    color: Theme.base01
                    border.width: 1
                    border.color: Theme.base02
                    clip: true

                    ListView {
                        id: listView
                        anchors.fill: parent
                        anchors.margins: 6
                        clip: true
                        spacing: 3
                        model: root.entries
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index

                            property string thumbUrl: ""

                            readonly property bool selected: index === root.selectedIndex
                            readonly property bool isImage: modelData.kind === "image"

                            width: ListView.view.width
                            height: 46
                            radius: 5
                            color: selected
                                ? Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.18)
                                : rowArea.containsMouse ? Theme.base02 : "transparent"

                            Rectangle {
                                id: iconBox
                                anchors.left: parent.left
                                anchors.leftMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34
                                height: 34
                                radius: 4
                                color: Theme.base00

                                Image {
                                    visible: row.isImage && row.thumbUrl.length > 0
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    source: row.thumbUrl
                                }

                                Text {
                                    textFormat: Text.PlainText
                                    visible: !row.isImage || row.thumbUrl.length === 0
                                    anchors.centerIn: parent
                                    text: row.isImage ? "\u{f03e}" : "\u{f0ea}"
                                    color: Theme.base04
                                    font.family: Theme.font
                                    font.pixelSize: 16
                                }
                            }

                            Text {
                                textFormat: Text.PlainText
                                anchors.left: iconBox.right
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.isImage ? "Image" : String(row.modelData.preview || "(empty)")
                                color: row.selected ? Theme.base05 : Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.selectAbsolute(row.index);
                                    root.focusKeys();
                                }
                                onDoubleClicked: {
                                    root.selectAbsolute(row.index);
                                    root.copySelected();
                                }
                            }

                            Process {
                                id: thumbProc
                                command: ["clipboard-ctl", "preview", String(row.modelData.id)]
                                stdout: StdioCollector {
                                    waitForEnd: true
                                    onStreamFinished: {
                                        const path = String(text || "").trim();
                                        if (path.length > 0)
                                            row.thumbUrl = root.fileUrl(path);
                                    }
                                }
                            }

                            Component.onCompleted: {
                                if (isImage)
                                    thumbProc.running = true;
                            }
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        visible: root.entries.length === 0 && !root.loading
                        text: root.statusText.length > 0 ? root.statusText : "Clipboard history is empty"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 12
                        width: parent.width - 24
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }

                // ---- preview pane ----------------------------------------
                Rectangle {
                    width: mainRow.width - 320 - 12
                    height: parent.height
                    radius: 6
                    color: Theme.base01
                    border.width: 1
                    border.color: Theme.base02
                    clip: true

                    Image {
                        visible: root.selectedEntry !== null
                            && root.previewKind === "image"
                            && root.previewImage.length > 0
                        anchors.fill: parent
                        anchors.margins: 12
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        source: root.previewImage
                    }

                    Flickable {
                        id: previewFlick
                        visible: root.selectedEntry !== null && root.previewKind === "text"
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        contentWidth: width
                        contentHeight: previewTextItem.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        Text {
                            textFormat: Text.PlainText
                            id: previewTextItem
                            width: previewFlick.width
                            text: root.previewText
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 13
                            wrapMode: Text.WrapAnywhere
                            onTextChanged: previewFlick.contentY = 0
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        visible: root.selectedEntry === null
                        width: parent.width - 24
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: root.loading ? "Loading clipboard history…" : "Nothing selected"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 12
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.selectedEntry !== null && root.previewLoading
                        text: "Loading…"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 12
                    }
                }
            }

            // ---- footer ---------------------------------------------------
            Text {
                textFormat: Text.PlainText
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                height: 22
                verticalAlignment: Text.AlignVCenter
                text: root.statusText.length > 0
                    ? root.statusText
                    : "↑/↓ Navigate · Enter Copy · Del Delete · Shift+Del Clear all · Esc Close"
                color: root.statusText.length > 0 ? Theme.base08 : Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }

            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: 80
                height: 22
                radius: 5
                color: clearArea.containsMouse ? Theme.base08 : Theme.base02

                Text {
                    anchors.centerIn: parent
                    text: "Clear all"
                    color: root.entries.length > 0 ? Theme.base05 : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.requestClear()
                }
            }

            // ---- clear confirmation --------------------------------------
            Rectangle {
                visible: root.clearConfirmOpen
                anchors.fill: parent
                z: 20
                radius: 6
                color: Qt.rgba(Theme.base00.r, Theme.base00.g, Theme.base00.b, 0.94)
                border.width: 2
                border.color: Theme.base08

                Column {
                    anchors.centerIn: parent
                    spacing: 12

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Clear all clipboard history?"
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "This removes every saved clip and cannot be undone."
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10

                        Rectangle {
                            width: 84
                            height: 28
                            radius: 5
                            color: cancelArea.containsMouse ? Theme.base02 : Theme.base01
                            border.width: 1
                            border.color: Theme.base02

                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: cancelArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.cancelClear()
                            }
                        }

                        Rectangle {
                            width: 96
                            height: 28
                            radius: 5
                            color: confirmArea.containsMouse ? Theme.base08 : Theme.base0F

                            Text {
                                anchors.centerIn: parent
                                text: "Clear all"
                                color: Theme.base00
                                font.family: Theme.font
                                font.pixelSize: 11
                                font.bold: true
                            }
                            MouseArea {
                                id: confirmArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.confirmClear()
                            }
                        }
                    }
                }
            }
        }
    }

    Process {
        id: listProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.applyList(text)
        }
        onExited: function(exitCode) {
            root.loading = false;
            if (exitCode !== 0 && root.entries.length === 0)
                root.statusText = "Could not read clipboard history";
            if (root.reloadPending) {
                root.reloadPending = false;
                root.reload();
            }
        }
    }

    Process {
        id: previewProc
        property int seq: 0
        property bool expectedStop: false
        property bool pendingStart: false
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (previewProc.expectedStop || previewProc.seq !== root.previewSeq)
                    return;
                const selectedId = root.selectedEntry ? String(root.selectedEntry.id) : "";
                if (selectedId !== root.previewTargetId)
                    return;
                const value = String(text || "");
                if (root.previewKind === "image")
                    root.previewImage = value.trim().length > 0 ? root.fileUrl(value.trim()) : "";
                else
                    root.previewText = value;
                root.previewLoading = false;
            }
        }
        onExited: function(exitCode) {
            if (previewProc.pendingStart) {
                previewProc.pendingStart = false;
                previewProc.expectedStop = false;
                const entry = root.selectedEntry;
                if (entry && root.opened)
                    root.startPreview(entry, root.previewSeq);
                return;
            }
            if (previewProc.expectedStop) {
                previewProc.expectedStop = false;
                return;
            }
            if (previewProc.seq !== root.previewSeq)
                return;
            const selectedId = root.selectedEntry ? String(root.selectedEntry.id) : "";
            if (selectedId !== root.previewTargetId)
                return;
            root.previewLoading = false;
            if (exitCode !== 0) {
                root.previewText = "";
                root.previewImage = "";
                root.statusText = "Could not read the selected clipboard entry";
            }
        }
    }

    Process {
        id: copyProc
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                root.statusText = "Could not copy clipboard entry";
                root.focusKeys();
            } else {
                root.close();
            }
        }
    }

    Process {
        id: deleteProc
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                root.statusText = "Could not delete clipboard entry";
                root.focusKeys();
                return;
            }
            root.reload(root.selectedIndex);
        }
    }

    Process {
        id: clearProc
        command: ["clipboard-ctl", "clear"]
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                root.statusText = "Could not clear clipboard history";
                root.focusKeys();
                return;
            }
            root.statusText = "";
            root.reload(0);
        }
    }
}
