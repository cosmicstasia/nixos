// Per-display panel: brightness (internal brightnessctl, external ddcutil when
// available), scale presets, resolution/refresh rate from advertised modes,
// rotation, mirror/extend and arrangement. Changes apply at runtime through
// monitor-ctl (hyprctl eval) and persist in
// ~/.local/state/dotfiles/monitors/settings.
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

Panel {
    id: root

    property var displays: []
    property string selectedName: ""
    property int brightness: -1
    property int pendingBrightness: -1
    property bool busy: false
    property string errorText: ""
    // Scale, mode and rotation can leave a screen unreadable, so they are not
    // saved until confirmed, and go back by themselves otherwise.
    property bool trying: false
    property int confirmLeft: 0
    readonly property bool confirming: root.confirmLeft > 0

    readonly property var scalePresets: ["1", "1.25", "1.5", "2", "3", "4"]
    readonly property var activeDisplays: {
        const out = [];
        for (let i = 0; i < root.displays.length; i++) {
            const d = root.displays[i];
            if (!d || !d.name || !(Number(d.width) > 0))
                continue;
            out.push(d);
        }
        return out;
    }
    readonly property var current: {
        const list = root.activeDisplays;
        if (root.selectedName)
            for (let i = 0; i < list.length; i++)
                if (list[i].name === root.selectedName)
                    return list[i];
        for (let j = 0; j < list.length; j++)
            if (list[j].focused)
                return list[j];
        return list.length > 0 ? list[0] : null;
    }
    readonly property var currentScales: root.current
        ? Model.availableScales(root.scalePresets, root.current.width, root.current.height) : []
    readonly property var currentResolutions: root.current
        ? Model.resolutionOptions(root.current.availableModes, root.current.width, root.current.height) : []
    readonly property var currentRefreshes: root.current
        ? Model.refreshOptions(root.current.availableModes, root.current.width, root.current.height) : []

    readonly property var internalDisplay: {
        for (let i = 0; i < root.activeDisplays.length; i++)
            if (/^(eDP|LVDS|DSI)-/.test(root.activeDisplays[i].name))
                return root.activeDisplays[i];
        return null;
    }
    readonly property var externalDisplay: {
        const list = root.activeDisplays.filter(d => !/^(eDP|LVDS|DSI)-/.test(d.name));
        for (let i = 0; i < list.length; i++)
            if (list[i].name === root.selectedName)
                return list[i];
        return list.length > 0 ? list[0] : null;
    }
    readonly property bool mirroredNow: root.externalDisplay !== null
        && root.externalDisplay.mirrorOf !== undefined
        && root.externalDisplay.mirrorOf !== null
        && root.externalDisplay.mirrorOf !== "none"

    readonly property var layoutDisplays: root.activeDisplays.filter(d =>
        !(d.mirrorOf && d.mirrorOf !== "none"))
    readonly property var layoutRects: {
        const out = [];
        for (let i = 0; i < root.layoutDisplays.length; i++)
            out.push(Model.logicalRect(root.layoutDisplays[i]));
        return out;
    }

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function displayTitle(display) {
        return Model.displayTitle(display, "Built-in Display");
    }

    function titleForName(name) {
        const list = root.activeDisplays;
        for (let i = 0; i < list.length; i++)
            if (list[i].name === name)
                return root.displayTitle(list[i]);
        return name;
    }

    function refresh() {
        if (!listProc.running)
            listProc.running = true;
    }

    function selectDisplay(name) {
        if (!name || root.selectedName === name)
            return;
        root.selectedName = name;
        brightnessSetTimer.stop();
        root.brightness = -1;
        root.queryBrightness();
    }

    function queryBrightness() {
        if (!root.current) {
            root.brightness = -1;
            return;
        }
        if (brightnessProc.running) {
            brightnessQueued = true;
            return;
        }
        brightnessQueued = false;
        brightnessProc.command = ["monitor-ctl", "brightness", root.current.name];
        brightnessProc.running = true;
    }

    property bool brightnessQueued: false

    function setBrightness(value) {
        if (!root.current)
            return;
        const pct = Model.clampBrightness(value * 100);
        root.brightness = pct;
        root.pendingBrightness = pct;
        brightnessSetTimer.restart();
    }

    function runAction(args) {
        if (actionProc.running || root.busy || root.confirming)
            return;
        root.errorText = "";
        root.busy = true;
        root.trying = args[0] === "try";
        actionProc.command = ["monitor-ctl"].concat(args);
        actionProc.running = true;
    }

    // Tries a change on the selected display. The others make room, or close
    // up, in the same step.
    function tryChange(kind, value, changes) {
        const name = root.current.name;
        const after = Model.logicalRect(Object.assign({}, root.current, changes));
        const next = Model.closeUp(root.layoutRects.map(r => r.name === name ? after : r), name);
        root.runAction(["try", kind, name, String(value)]
            .concat((next || []).map(r => r.name + "=" + r.x + "x" + r.y)));
    }

    function setScale(scale) {
        if (!root.current || !scale)
            return;
        root.tryChange("scale", scale, {
            scale: Model.cleanScale(scale, root.current.width, root.current.height)
        });
    }

    function setResolution(resolution) {
        if (!root.current || !resolution)
            return;
        const size = String(resolution).split("@")[0].split("x").map(Number);
        root.tryChange("mode", resolution, {
            width: size[0],
            height: size[1],
            scale: Model.cleanScale(root.current.scale, size[0], size[1])
        });
    }

    function setRefresh(rate) {
        if (!root.current || !rate)
            return;
        root.tryChange("mode", root.current.width + "x" + root.current.height + "@" + String(rate), {});
    }

    function setRotation(degrees) {
        if (!root.current)
            return;
        root.tryChange("rotate", degrees, { transform: Number(degrees) / 90 });
    }

    function setMirror(mirror) {
        if (!root.internalDisplay || !root.externalDisplay)
            return;
        root.runAction(["mirror", root.externalDisplay.name,
            mirror ? root.internalDisplay.name : "off"]);
    }

    function applyLayout(rects) {
        if (!rects || rects.length === 0)
            return;
        const args = ["layout"];
        for (let i = 0; i < rects.length; i++)
            args.push(rects[i].name + "=" + rects[i].x + "x" + rects[i].y);
        root.runAction(args);
    }

    function placeDisplay(side) {
        if (!root.current || root.layoutRects.length < 2)
            return;
        const rects = Model.placeDisplay(root.layoutRects, root.current.name, side);
        if (rects)
            root.applyLayout(rects);
    }

    // Keeping saves the tried display only; save where the others went too.
    property string resized: ""
    onLayoutRectsChanged: if (root.resized !== "")
        Qt.callLater(root.saveLayout)
    function saveLayout() {
        if (root.busy || root.confirming || root.resized === "")
            return;
        const name = root.resized;
        root.resized = "";
        if (root.layoutRects.length > 1)
            root.applyLayout(Model.closeUp(root.layoutRects, name) || root.layoutRects);
    }

    function keepChange() {
        root.confirmLeft = 0;
        root.resized = root.current ? root.current.name : "";
        root.runAction(["keep"]);
    }

    function revertChange() {
        root.confirmLeft = 0;
        root.trying = false;
        // Detached: closing the panel destroys it, and this must still happen.
        Quickshell.execDetached(["monitor-ctl", "revert"]);
        revertRefresh.restart();
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.confirming
        onTriggered: {
            if (root.confirmLeft <= 1)
                root.revertChange();
            else
                root.confirmLeft--;
        }
    }

    Timer {
        id: revertRefresh
        interval: 900
        onTriggered: root.refresh()
    }

    Component.onCompleted: refresh()

    onOpenedChanged: {
        if (!root.opened && (root.confirming || (root.busy && root.trying)))
            root.revertChange();
        if (root.opened) {
            root.errorText = "";
            root.refresh();
            brightnessKick.restart();
        } else {
            root.pendingBrightness = -1;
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

    component OptionPill: Rectangle {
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
        implicitWidth: pillText.implicitWidth + 18

        Text {
            textFormat: Text.PlainText
            id: pillText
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

    Timer {
        id: brightnessKick
        interval: 120
        repeat: false
        onTriggered: if (root.opened)
            root.queryBrightness()
    }

    Timer {
        id: actionRefreshKick
        interval: 220
        repeat: false
        onTriggered: {
            root.refresh();
            root.queryBrightness();
        }
    }

    Timer {
        id: brightnessSetTimer
        interval: 110
        repeat: false
        onTriggered: {
            if (!root.selectedName || root.pendingBrightness < 1)
                return;
            if (brightnessSetProc.running) {
                brightnessSetTimer.restart();
                return;
            }
            brightnessSetProc.command = ["monitor-ctl", "set-brightness",
                root.selectedName, String(root.pendingBrightness)];
            brightnessSetProc.running = true;
        }
    }

    Process {
        id: listProc
        command: ["monitor-ctl", "list"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const parsed = Model.parseDisplays(text);
                root.displays = parsed;
                const list = parsed.filter(d => d && d.name && Number(d.width) > 0);
                if (!root.selectedName || !list.some(d => d.name === root.selectedName)) {
                    let pick = "";
                    for (let i = 0; i < list.length; i++) {
                        if (list[i].focused) {
                            pick = list[i].name;
                            break;
                        }
                    }
                    root.selectedName = pick || (list.length > 0 ? list[0].name : "");
                }
                Qt.callLater(root.queryBrightness);
            }
        }
    }

    Process {
        id: brightnessProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                // A slow monitor can answer in the middle of a drag.
                if (brightnessSetTimer.running || brightnessSetProc.running)
                    return;
                const value = parseInt(String(text || "").trim(), 10);
                root.brightness = isNaN(value) || value < 1 ? -1 : value;
            }
        }
        onExited: function() {
            if (root.brightnessQueued) {
                root.brightnessQueued = false;
                Qt.callLater(root.queryBrightness);
            }
        }
    }

    Process {
        id: brightnessSetProc
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const message = String(text || "").trim();
                if (message.length > 0)
                    root.errorText = message;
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
            root.busy = false;
            if (code === 0 && root.trying && root.opened)
                root.confirmLeft = 15;
            root.trying = false;
            if (code !== 0) {
                const message = String(actionErr.text || "").trim();
                root.errorText = message.length > 0 ? message : "Display change failed";
            }
            actionRefreshKick.restart();
        }
    }

    BarPopover {
        id: overlay
        shown: root.opened
        title: "Display"
        cardWidth: 560
        popoverName: "monitor-popover"
        anchorItem: Ui.popoverOwner === root.pluginId ? Ui.popoverAnchor : null
        onDismissed: root.close()

        Flickable {
            id: monitorFlick
            width: parent.width
            implicitHeight: Math.min(monitorColumn.implicitHeight, 600, Math.max(200, overlay.height - 130))
            height: implicitHeight
            contentWidth: width
            contentHeight: monitorColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: monitorColumn
                width: monitorFlick.width
                spacing: 12

                Row {
                    width: parent.width
                    spacing: 8

                    SectionLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.activeDisplays.length > 1 ? "Displays" : "Display"
                    }

                    Repeater {
                        model: root.activeDisplays

                        OptionPill {
                            required property var modelData
                            label: root.displayTitle(modelData)
                            active: root.current !== null && root.current.name === modelData.name
                            onClicked: root.selectDisplay(modelData.name)
                        }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 26
                        height: 26
                        radius: 13
                        color: refreshArea.containsMouse ? Theme.base02 : Theme.base01
                        Text {
                            anchors.centerIn: parent
                            text: "\u{f021}"
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 12
                        }
                        MouseArea {
                            id: refreshArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.refresh()
                        }
                    }
                }

                Rectangle {
                    visible: root.confirming
                    width: parent.width
                    height: 44
                    radius: 6
                    color: Theme.base01
                    border.width: 1
                    border.color: Theme.base0D

                    Text {
                        textFormat: Text.PlainText
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Keep these display settings? Reverting in " + root.confirmLeft + "s"
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        OptionPill { label: "Revert"; onClicked: root.revertChange() }
                        OptionPill { label: "Keep"; active: true; onClicked: root.keepChange() }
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

                Text {
                    visible: root.current === null
                    width: parent.width
                    text: "No active displays found."
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }

                Column {
                    visible: root.current !== null
                    width: parent.width
                    spacing: 3

                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.current
                            ? root.displayTitle(root.current) + "  (" + root.current.name + ")"
                            : ""
                        color: Theme.base0D
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.current
                            ? root.current.width + "×" + root.current.height + " · "
                                + Math.round(Number(root.current.refreshRate) || 0) + " Hz · "
                                + Model.normalizeScale(root.current.scale) + "x · "
                                + root.current.x + "," + root.current.y
                                + (root.mirroredNow && root.externalDisplay
                                    && root.current.name === root.externalDisplay.name
                                    ? " · mirroring " + root.externalDisplay.mirrorOf : "")
                            : ""
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }

                // ---- Brightness -----------------------------------------
                Column {
                    visible: root.current !== null && root.brightness >= 0
                    width: parent.width
                    spacing: 5

                    Item {
                        width: parent.width
                        height: Math.max(brightnessLabel.implicitHeight, brightnessPct.implicitHeight)
                        SectionLabel {
                            id: brightnessLabel
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Brightness"
                        }
                        Text {
                            textFormat: Text.PlainText
                            id: brightnessPct
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.brightness + "%"
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 11
                        }
                    }

                    Rectangle {
                        id: brightnessTrack
                        width: parent.width
                        height: 8
                        radius: 4
                        color: Theme.base02
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, root.brightness / 100))
                            height: parent.height
                            radius: 4
                            color: Theme.base0D
                        }
                        Rectangle {
                            x: parent.width * Math.max(0, Math.min(1, root.brightness / 100)) - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            height: 16
                            radius: 8
                            color: Theme.base05
                            border.width: 2
                            border.color: Theme.base0D
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -8
                            function setFromX(mx) {
                                const fraction = Math.max(0, Math.min(1, (mx - 8) / brightnessTrack.width));
                                root.setBrightness(fraction);
                            }
                            onPressed: mouse => setFromX(mouse.x)
                            onPositionChanged: mouse => {
                                if (pressed)
                                    setFromX(mouse.x);
                            }
                        }
                    }
                }

                // ---- Scale ----------------------------------------------
                Column {
                    visible: root.current !== null && root.currentScales.length > 0
                    width: parent.width
                    spacing: 6

                    SectionLabel { text: "Scale" }

                    Row {
                        spacing: 6
                        Repeater {
                            model: root.currentScales
                            OptionPill {
                                required property string modelData
                                label: root.current
                                    ? Model.cleanScale(modelData, root.current.width, root.current.height) + "x"
                                    : modelData
                                active: root.current !== null
                                    && Model.normalizeScale(root.current.scale)
                                        === Model.cleanScale(modelData, root.current.width, root.current.height)
                                enabled: !root.busy && !root.confirming
                                onClicked: root.setScale(modelData)
                            }
                        }
                    }
                }

                // ---- Resolution -----------------------------------------
                Column {
                    visible: root.current !== null && root.currentResolutions.length > 0
                    width: parent.width
                    spacing: 6

                    SectionLabel { text: "Resolution" }

                    Row {
                        spacing: 6
                        Repeater {
                            model: root.currentResolutions
                            OptionPill {
                                required property string modelData
                                label: Model.resolutionLabel(modelData)
                                active: root.current !== null
                                    && (root.current.width + "x" + root.current.height) === modelData
                                enabled: !root.busy && !root.confirming
                                onClicked: root.setResolution(modelData)
                            }
                        }
                    }
                }

                // ---- Refresh rate ---------------------------------------
                Column {
                    visible: root.current !== null && root.currentRefreshes.length > 0
                    width: parent.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: Math.max(refreshLabel.implicitHeight, refreshNow.implicitHeight)
                        SectionLabel {
                            id: refreshLabel
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Refresh rate"
                        }
                        Text {
                            textFormat: Text.PlainText
                            id: refreshNow
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.current
                                ? Math.round(Number(root.current.refreshRate) || 0) + " Hz"
                                : ""
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 11
                        }
                    }

                    Row {
                        spacing: 6
                        Repeater {
                            model: root.currentRefreshes
                            OptionPill {
                                required property var modelData
                                label: modelData.label + " Hz"
                                active: root.current !== null
                                    && Math.round(Number(root.current.refreshRate) || 0) === Number(modelData.label)
                                enabled: !root.busy && !root.confirming
                                onClicked: root.setRefresh(modelData.rate)
                            }
                        }
                    }
                }

                // ---- Rotation ------------------------------------------
                Column {
                    visible: root.current !== null
                    width: parent.width
                    spacing: 6

                    SectionLabel { text: "Rotation" }

                    Row {
                        spacing: 6
                        Repeater {
                            model: [0, 90, 180, 270]
                            OptionPill {
                                required property int modelData
                                label: modelData + "°"
                                active: root.current !== null
                                    && (Number(root.current.transform) % 4) === Math.round(modelData / 90)
                                enabled: !root.busy && !root.confirming
                                onClicked: root.setRotation(modelData)
                            }
                        }
                    }
                }

                // ---- Mirror / extend -----------------------------------
                Column {
                    visible: root.current !== null && root.internalDisplay !== null && root.externalDisplay !== null
                    width: parent.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: Math.max(mirrorLabel.implicitHeight, mirrorHint.implicitHeight)
                        SectionLabel {
                            id: mirrorLabel
                            anchors.verticalCenter: parent.verticalCenter
                            text: "External display mode"
                        }
                        Text {
                            textFormat: Text.PlainText
                            id: mirrorHint
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.externalDisplay ? root.externalDisplay.name : ""
                            color: Theme.base03
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                    }

                    Row {
                        spacing: 6
                        OptionPill {
                            label: "Mirror"
                            active: root.mirroredNow
                            enabled: !root.busy && !root.confirming
                            onClicked: root.setMirror(true)
                        }
                        OptionPill {
                            label: "Extend"
                            active: !root.mirroredNow
                            enabled: !root.busy && !root.confirming
                            onClicked: root.setMirror(false)
                        }
                    }
                }

                // ---- Layout / positioning ------------------------------
                Column {
                    visible: root.current !== null && root.layoutRects.length > 0
                    width: parent.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: Math.max(layoutLabel.implicitHeight, layoutHint.implicitHeight)
                        SectionLabel {
                            id: layoutLabel
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Arrangement"
                        }
                        Text {
                            textFormat: Text.PlainText
                            id: layoutHint
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.layoutRects.length > 1
                                ? "Drag displays or use the position buttons"
                                : "Single display"
                            color: Theme.base03
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                    }

                    Item {
                        id: layoutMap
                        width: parent.width
                        height: 110

                        readonly property var bounds: {
                            const rects = root.layoutRects;
                            const b = { x: Infinity, y: Infinity, right: -Infinity, bottom: -Infinity, w: 1, h: 1 };
                            for (let i = 0; i < rects.length; i++) {
                                b.x = Math.min(b.x, rects[i].x);
                                b.y = Math.min(b.y, rects[i].y);
                                b.right = Math.max(b.right, rects[i].x + rects[i].w);
                                b.bottom = Math.max(b.bottom, rects[i].y + rects[i].h);
                            }
                            if (!isFinite(b.x)) { b.x = 0; b.y = 0; b.right = 1; b.bottom = 1; }
                            b.w = Math.max(1, b.right - b.x);
                            b.h = Math.max(1, b.bottom - b.y);
                            return b;
                        }
                        readonly property real ratio: Math.min(width * 0.78 / bounds.w, 88 / bounds.h)
                        readonly property real offsetX: (width - bounds.w * ratio) / 2
                        readonly property real offsetY: (height - bounds.h * ratio) / 2

                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: Theme.base01
                            border.width: 1
                            border.color: Theme.base02
                        }

                        Repeater {
                            model: root.layoutRects

                            Rectangle {
                                id: screenRect
                                required property var modelData
                                property real dragX: 0
                                property real dragY: 0
                                property real pressX: 0
                                property real pressY: 0
                                readonly property bool isCurrent: root.current !== null
                                    && root.current.name === modelData.name
                                x: layoutMap.offsetX + (modelData.x - layoutMap.bounds.x) * layoutMap.ratio + dragX
                                y: layoutMap.offsetY + (modelData.y - layoutMap.bounds.y) * layoutMap.ratio + dragY
                                width: Math.max(28, modelData.w * layoutMap.ratio - 2)
                                height: Math.max(18, modelData.h * layoutMap.ratio - 2)
                                radius: 4
                                color: isCurrent ? root.tint(Theme.base0D, 0.32) : Theme.base02
                                border.width: isCurrent ? 2 : 1
                                border.color: isCurrent ? Theme.base0D : Theme.base03

                                Text {
                                    textFormat: Text.PlainText
                                    anchors.centerIn: parent
                                    width: parent.width - 6
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: root.titleForName(screenRect.modelData.name)
                                    color: Theme.base05
                                    font.family: Theme.font
                                    font.pixelSize: 10
                                    font.bold: screenRect.isCurrent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton
                                    preventStealing: true
                                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                    onPressed: mouse => {
                                        root.selectDisplay(screenRect.modelData.name);
                                        const point = mapToItem(layoutMap, mouse.x, mouse.y);
                                        screenRect.pressX = point.x;
                                        screenRect.pressY = point.y;
                                    }
                                    onPositionChanged: mouse => {
                                        if (!(pressedButtons & Qt.LeftButton))
                                            return;
                                        const point = mapToItem(layoutMap, mouse.x, mouse.y);
                                        screenRect.dragX = point.x - screenRect.pressX;
                                        screenRect.dragY = point.y - screenRect.pressY;
                                    }
                                    onReleased: mouse => {
                                        if (mouse.button !== Qt.LeftButton)
                                            return;
                                        const moved = Math.abs(screenRect.dragX) + Math.abs(screenRect.dragY) > 3;
                                        const draggedX = screenRect.x;
                                        const draggedY = screenRect.y;
                                        screenRect.dragX = 0;
                                        screenRect.dragY = 0;
                                        if (!moved || root.layoutRects.length < 2)
                                            return;
                                        const x = layoutMap.bounds.x + (draggedX - layoutMap.offsetX) / layoutMap.ratio;
                                        const y = layoutMap.bounds.y + (draggedY - layoutMap.offsetY) / layoutMap.ratio;
                                        const rects = Model.dropDisplay(root.layoutRects,
                                            screenRect.modelData.name, x, y, 8 / layoutMap.ratio);
                                        if (rects)
                                            root.applyLayout(rects);
                                    }
                                    onCanceled: {
                                        screenRect.dragX = 0;
                                        screenRect.dragY = 0;
                                    }
                                }
                            }
                        }
                    }

                    Row {
                        visible: root.layoutRects.length > 1 && !root.mirroredNow
                        spacing: 6
                        SectionLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Position"
                        }
                        Repeater {
                            model: [["left", "Left"], ["right", "Right"], ["above", "Above"], ["below", "Below"]]

                            OptionPill {
                                required property var modelData
                                label: modelData[1]
                                enabled: !root.busy && !root.confirming
                                onClicked: root.placeDisplay(modelData[0])
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "Saved for this display. Scale, resolution, refresh rate and rotation go back after 15 seconds unless you keep them."
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 9
                }
            }
        }
    }
}
