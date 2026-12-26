// Base item for manifest bar-widget plugins. Bar.qml injects bar, settings,
// pluginHost and pluginId into the loaded component. Keep the 22px implicit
// height and let the bar's WidgetChip-like hover/click handling live in the
// plugin, or use the helpers below. SUPER+drag reordering is handled here so
// every plugin bar widget participates in the same BarState layout as the
// built-in widgets.
import QtQuick
import Quickshell.Io
import ".."

Item {
    id: root

    property string pluginId: ""
    property string moduleName: ""
    property var bar: null
    property var pluginHost: null
    property var manifest: null
    property var settings: ({})
    readonly property bool hovered: mouseArea.containsMouse
    readonly property bool opened: false
    readonly property bool panelOpen: !!(root.pluginHost
        && root.pluginHost.openPanels
        && root.pluginHost.openPanels[root.pluginId] === true)
    // Pointer x relative to the widget while hovered, for widgets that map
    // hover position to an individual icon.
    property real pointerX: -1

    // Middle of the widget on the bar, for popups. mapToItem() is not tracked
    // by bindings, so add up the positions, which are: this follows every move.
    readonly property real centerX: {
        let x = root.width / 2;
        for (let item = root; item; item = item.parent)
            x += item.x;
        return x;
    }

    signal clicked(var mouse)
    signal scrolled(var wheel)

    implicitWidth: 24
    implicitHeight: 22

    function setting(name, fallback) {
        var value = root.settings ? root.settings[name] : undefined;
        return value === undefined || value === null ? fallback : value;
    }

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function openPanel() {
        if (!root.pluginHost)
            return;
        Ui.detail = "";
        Ui.calendarOpen = false;
        Ui.quickOpen = false;
        Ui.closeTrayMenu();
        Ui.setPopoverAnchor(root.pluginId, root);
        root.pluginHost.openPlugin(root.pluginId, "");
    }

    function closePanel() {
        if (root.pluginHost)
            root.pluginHost.closePlugin(root.pluginId);
    }

    function dragCheckCommand() {
        return ["sh", "-c",
            "dir=\"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr\"; sig=$(ls -t \"$dir\" | head -1); HYPRLAND_INSTANCE_SIGNATURE=$sig hyprctl repl 'return hl.is_key_down(133) or hl.is_key_down(134)'"];
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

        property bool pressTracking: false
        property bool movedPastThreshold: false
        property bool dragCheckPending: false
        property bool draggingInternal: false
        property bool suppressClick: false
        property real pressX: 0
        property real pressY: 0
        property real lastX: 0
        property real lastY: 0

        function requestDragCheck() {
            if (!root.bar || dragCheckPending || draggingInternal)
                return;
            if (dragCheck.running)
                return;
            dragCheckPending = true;
            dragCheck.command = root.dragCheckCommand();
            dragCheck.running = true;
        }

        onPressed: mouse => {
            root.pointerX = mouse.x;
            suppressClick = false;
            pressTracking = !!root.bar && mouse.button === Qt.LeftButton;
            movedPastThreshold = false;
            dragCheckPending = false;
            draggingInternal = false;
            pressX = mouse.x;
            pressY = mouse.y;
            const p = mouseArea.mapToItem(null, mouse.x, mouse.y);
            lastX = p.x;
            lastY = p.y;
        }
        onPositionChanged: mouse => {
            root.pointerX = mouse.x;
            const p = mouseArea.mapToItem(null, mouse.x, mouse.y);
            lastX = p.x;
            lastY = p.y;
            if (!pressTracking)
                return;
            if (draggingInternal) {
                if (root.bar)
                    root.bar.updateWidgetDrag(p.x);
                return;
            }
            if (!movedPastThreshold) {
                const dx = mouse.x - pressX;
                const dy = mouse.y - pressY;
                if (dx * dx + dy * dy >= 25) {
                    movedPastThreshold = true;
                    requestDragCheck();
                }
            }
        }
        onReleased: mouse => {
            const p = mouseArea.mapToItem(null, mouse.x, mouse.y);
            if (draggingInternal) {
                draggingInternal = false;
                suppressClick = true;
                if (root.bar)
                    root.bar.endWidgetDrag(p.x);
            }
            pressTracking = false;
            dragCheckPending = false;
        }
        onCanceled: {
            if (draggingInternal) {
                draggingInternal = false;
                if (root.bar)
                    root.bar.cancelWidgetDrag();
            }
            pressTracking = false;
            dragCheckPending = false;
        }
        // Entering, or the widget resizing under a still pointer, moves mouseX
        // without a position event.
        onEntered: root.pointerX = mouseX
        onMouseXChanged: if (containsMouse)
            root.pointerX = mouseX
        onExited: root.pointerX = -1
        onClicked: mouse => {
            if (suppressClick) {
                suppressClick = false;
                return;
            }
            root.clicked(mouse);
        }
        onWheel: wheel => root.scrolled(wheel)

        Process {
            id: dragCheck
            running: false
            command: []
            stdout: StdioCollector {
                id: dragCheckOut
                waitForEnd: true
            }
            onExited: code => {
                if (!mouseArea.dragCheckPending)
                    return;
                mouseArea.dragCheckPending = false;
                const held = code === 0 && String(dragCheckOut.text || "").trim() === "true";
                if (held && mouseArea.pressTracking && !mouseArea.draggingInternal && root.bar) {
                    mouseArea.draggingInternal = true;
                    root.bar.beginWidgetDrag(root.pluginId, mouseArea.lastX);
                    root.bar.updateWidgetDrag(mouseArea.lastX);
                }
            }
        }
    }
}
