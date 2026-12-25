// One screen's bottom dock: apps grid button, pinned/running app icons,
// hover card with window titles, right-click actions, drag reordering of
// pinned apps and wheel cycling through windows.
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../.."

PanelWindow {
    id: root

    property var dockService: null

    readonly property int dockHeight: 64
    readonly property int shelfHeight: 56
    readonly property int shelfBottomMargin: 8
    readonly property int slotSize: 46
    readonly property int iconSize: 32
    readonly property int tooltipWidth: 300
    readonly property int menuWidth: 204

    property string hoveredKey: ""
    property real hoveredCenter: 0
    property string menuKey: ""
    property real menuCenter: 0
    property bool menuOpen: false
    property string dragKey: ""
    property real dragX: 0
    property int dragTargetIndex: -1

    visible: root.dockService !== null && root.dockService.dockEnabled
    color: "transparent"
    implicitHeight: root.dockHeight
    anchors {
        bottom: true
        left: true
        right: true
    }
    // Auto reserves the dock height as a bottom exclusive zone, so tiled
    // windows (and their gaps) sit above the dock instead of underneath it.
    exclusionMode: ExclusionMode.Auto
    WlrLayershell.namespace: "dotfiles-dock"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    readonly property var hoveredItem: {
        if (!root.dockService || root.hoveredKey === "")
            return null;
        if (root.hoveredKey === "__apps__")
            return ({ key: "__apps__", synthetic: true });
        return root.dockService.itemForId(root.hoveredKey);
    }

    readonly property bool showTooltip: root.visible && root.hoveredKey !== ""
        && root.hoveredItem !== null && !root.menuOpen && root.dragKey === ""
        && !(root.dockService && root.dockService.gridOpen)

    readonly property var menuItem: {
        if (!root.menuOpen || !root.dockService || root.menuKey === "")
            return null;
        return root.dockService.itemForId(root.menuKey);
    }

    readonly property var menuActions: {
        const item = root.menuItem;
        if (!item)
            return [];
        return [
            {
                id: "pin",
                glyph: "\u{f08d}",
                label: item.pinned ? "Unpin from Dock" : "Pin to Dock",
                enabled: true
            },
            {
                id: "new",
                glyph: "\u{f067}",
                label: "New Window",
                enabled: !!item.entry
            }
        ];
    }

    readonly property int pinnedCount: {
        const list = root.dockService ? root.dockService.items : [];
        let count = 0;
        while (count < list.length && list[count].pinned)
            count++;
        return count;
    }

    function computeTooltip() {
        const item = root.hoveredItem;
        if (!item)
            return ({ title: "", status: "", active: false, lines: [], hint: "" });
        if (item.synthetic) {
            return ({
                title: "Applications",
                status: "App grid",
                active: !!(root.dockService && root.dockService.gridOpen),
                lines: [],
                hint: "Click to show every app · SUPER+Alt+D"
            });
        }
        const lines = [];
        const windows = item.windows || [];
        for (let i = 0; i < windows.length && i < 3; i++) {
            const win = windows[i];
            let line = win.title || "Untitled window";
            if (win.workspaceName === "special:minimized")
                line += "  ·  minimized";
            else if (win.workspaceId >= 1)
                line += "  ·  workspace " + win.workspaceId;
            lines.push(line);
        }
        if (windows.length > 3)
            lines.push("+" + (windows.length - 3) + " more window" + (windows.length - 3 === 1 ? "" : "s"));
        let status = item.running
            ? (windows.length === 1 ? "Running" : windows.length + " windows")
            : "Pinned · not running";
        if (item.active)
            status = "Active · " + status;
        return ({
            title: item.name || item.key,
            status: status,
            active: item.active === true,
            lines: lines,
            hint: item.running
                ? "Click cycles windows · Middle-click opens a new window · Right-click for options"
                : "Click to launch · Right-click for options"
        });
    }

    readonly property var tooltipDetails: root.computeTooltip()

    function openMenu(item, center) {
        if (!item || item.synthetic)
            return;
        root.menuKey = String(item.key || "");
        if (root.menuKey === "")
            return;
        root.menuCenter = center;
        root.menuOpen = true;
        root.hoveredKey = "";
    }

    function closeMenu() {
        root.menuOpen = false;
        root.menuKey = "";
    }

    function beginDrag(key, x) {
        root.hoveredKey = "";
        root.dragKey = key;
        root.dragX = x;
        root.updateDrag(x);
    }

    function updateDrag(x) {
        if (!root.dragKey)
            return;
        root.dragX = x;
        let best = 0;
        let bestDist = Infinity;
        const count = Math.min(root.pinnedCount, appRepeater.count);
        for (let i = 0; i < count; i++) {
            const item = appRepeater.itemAt(i);
            if (!item)
                continue;
            const center = item.mapToItem(null, item.width / 2, 0).x;
            const dist = Math.abs(x - center);
            if (dist < bestDist) {
                bestDist = dist;
                best = i;
            }
        }
        root.dragTargetIndex = best;
    }

    function endDrag() {
        if (root.dragKey && root.dragTargetIndex >= 0 && root.dockService)
            root.dockService.reorderPin(root.dragKey, root.dragTargetIndex);
        root.cancelDrag();
    }

    function cancelDrag() {
        root.dragKey = "";
        root.dragX = 0;
        root.dragTargetIndex = -1;
    }

    onVisibleChanged: {
        if (!visible) {
            root.hoveredKey = "";
            root.closeMenu();
            root.cancelDrag();
        }
    }

    Connections {
        target: root.dockService
        function onGridOpenChanged() {
            if (root.dockService && root.dockService.gridOpen) {
                root.hoveredKey = "";
                root.closeMenu();
            }
        }
    }

    Rectangle {
        id: shelf
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.shelfBottomMargin
        height: root.shelfHeight
        width: dockRow.implicitWidth + 24
        radius: 16
        color: root.tint(Theme.base00, 0.82)
        border.width: 1
        border.color: root.tint(Theme.base05, 0.13)

        Behavior on width {
            NumberAnimation {
                duration: 170
                easing.type: Easing.OutCubic
            }
        }

        // Soft top edge highlight, like the bar's glass surface.
        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                leftMargin: 18
                rightMargin: 18
            }
            height: 1
            radius: 1
            color: root.tint(Theme.base07, 0.08)
        }

        Row {
            id: dockRow
            anchors.centerIn: parent
            spacing: 4

            // Apps grid button (3x3 dots, drawn crisp and theme-colored).
            Rectangle {
                id: appsButton
                width: root.slotSize
                height: root.slotSize
                radius: 12
                readonly property bool active: !!(root.dockService && root.dockService.gridOpen)
                color: active ? root.tint(Theme.base0D, 0.18)
                    : appsArea.containsMouse ? root.tint(Theme.base05, 0.08) : "transparent"
                border.width: active ? 1 : 0
                border.color: root.tint(Theme.base0D, 0.45)

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Grid {
                    anchors.centerIn: parent
                    columns: 3
                    spacing: 3.5
                    scale: appsArea.containsMouse ? 1.08 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: 120
                            easing.type: Easing.OutCubic
                        }
                    }
                    Repeater {
                        model: 9
                        Rectangle {
                            width: 4
                            height: 4
                            radius: 1.2
                            color: appsButton.active || appsArea.containsMouse
                                ? Theme.base0D : Theme.base05
                        }
                    }
                }

                MouseArea {
                    id: appsArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onEntered: {
                        root.hoveredKey = "__apps__";
                        root.hoveredCenter = appsButton.mapToItem(null, appsButton.width / 2, 0).x;
                    }
                    onExited: {
                        if (root.hoveredKey === "__apps__")
                            root.hoveredKey = "";
                    }
                    onClicked: if (root.dockService) root.dockService.openApps()
                }
            }

            Rectangle {
                width: visible ? 1 : 0
                height: root.slotSize
                color: "transparent"
                visible: appRepeater.count > 0

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 24
                    radius: 0.5
                    color: root.tint(Theme.base05, 0.12)
                }
            }

            Repeater {
                id: appRepeater
                model: root.dockService ? root.dockService.items : []

                Item {
                    id: slot
                    required property var modelData

                    readonly property var item: modelData || ({})
                    readonly property var entry: slot.item.entry || null
                    readonly property string itemKey: String(slot.item.key || "")
                    readonly property bool running: slot.item.running === true
                    readonly property bool active: slot.item.active === true
                    readonly property bool pinned: slot.item.pinned === true
                    readonly property bool hovered: root.hoveredKey === slot.itemKey
                    readonly property bool dragging: root.dragKey === slot.itemKey
                    readonly property string iconSource: root.dockService
                        ? root.dockService.iconFor(slot.item) : ""

                    width: root.slotSize
                    height: root.slotSize
                    opacity: slot.dragging ? 0.35 : 1.0
                    scale: slot.hovered && root.dragKey === "" ? 1.12 : 1.0
                    transformOrigin: Item.Center

                    Behavior on opacity {
                        NumberAnimation { duration: 120 }
                    }
                    Behavior on scale {
                        NumberAnimation {
                            duration: 140
                            easing.type: Easing.OutCubic
                        }
                    }

                    // Divider between the pinned group and unpinned running apps.
                    Rectangle {
                        visible: slot.item.firstUnpinned === true
                        width: 1
                        height: 24
                        radius: 0.5
                        color: root.tint(Theme.base05, 0.12)
                        anchors.verticalCenter: parent.verticalCenter
                        x: -2.5
                    }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: 12
                        color: slot.active ? root.tint(Theme.base0D, 0.15)
                            : slot.hovered ? root.tint(Theme.base05, 0.08) : "transparent"
                        border.width: slot.hovered && !slot.active ? 1 : 0
                        border.color: root.tint(Theme.base05, 0.08)

                        Behavior on color {
                            ColorAnimation { duration: 120 }
                        }
                    }

                    Image {
                        id: icon
                        anchors.centerIn: parent
                        width: root.iconSize
                        height: root.iconSize
                        sourceSize.width: 96
                        sourceSize.height: 96
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        source: slot.iconSource
                        visible: status === Image.Ready
                    }

                    Text {
                        visible: icon.status !== Image.Ready
                        anchors.centerIn: parent
                        text: "\u{f108}"
                        color: slot.entry ? Theme.base05 : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 19
                    }

                    // Running / active indicator.
                    Rectangle {
                        visible: slot.running
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: 3
                        radius: 1.5
                        width: slot.active ? 16
                            : (slot.item.windowCount > 1 ? 10 : 6)
                        color: slot.active ? Theme.base0D : Theme.base0C

                        Behavior on width {
                            NumberAnimation {
                                duration: 140
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on color {
                            ColorAnimation { duration: 120 }
                        }
                    }

                    MouseArea {
                        id: slotArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor

                        property real pressX: 0
                        property bool pressedLeft: false
                        property bool dragStarted: false

                        onEntered: {
                            root.hoveredKey = slot.itemKey;
                            root.hoveredCenter = slot.mapToItem(null, slot.width / 2, 0).x;
                        }
                        onExited: {
                            if (root.hoveredKey === slot.itemKey)
                                root.hoveredKey = "";
                        }
                        onPressed: function(mouse) {
                            slotArea.pressedLeft = mouse.button === Qt.LeftButton;
                            slotArea.dragStarted = false;
                            slotArea.pressX = mouse.x;
                        }
                        onPositionChanged: function(mouse) {
                            if (!slotArea.pressedLeft || !slot.pinned || slot.itemKey === "")
                                return;
                            if (!slotArea.dragStarted && Math.abs(mouse.x - slotArea.pressX) > 8) {
                                slotArea.dragStarted = true;
                                root.beginDrag(slot.itemKey, slot.mapToItem(null, mouse.x, 0).x);
                            }
                            if (slotArea.dragStarted)
                                root.updateDrag(slot.mapToItem(null, mouse.x, 0).x);
                        }
                        onReleased: function(mouse) {
                            const wasDrag = slotArea.dragStarted;
                            slotArea.pressedLeft = false;
                            slotArea.dragStarted = false;
                            if (wasDrag) {
                                root.endDrag();
                                return;
                            }
                            if (!root.dockService)
                                return;
                            if (mouse.button === Qt.RightButton) {
                                root.openMenu(slot.item, slot.mapToItem(null, slot.width / 2, 0).x);
                            } else if (mouse.button === Qt.MiddleButton) {
                                root.dockService.launchEntry(slot.entry);
                            } else {
                                root.dockService.activateItem(slot.item);
                            }
                        }
                        onCanceled: {
                            root.cancelDrag();
                            slotArea.pressedLeft = false;
                            slotArea.dragStarted = false;
                        }
                        onWheel: function(wheel) {
                            if (!root.dockService)
                                return;
                            root.dockService.cycleItem(slot.item, wheel.angleDelta.y < 0 ? 1 : -1);
                            wheel.accepted = true;
                        }
                    }
                }
            }
        }

        // Insertion marker while dragging a pinned app.
        Rectangle {
            visible: root.dragKey !== "" && root.dragTargetIndex >= 0 && appRepeater.count > 0
            width: 2
            height: 34
            radius: 1
            color: Theme.base0D
            anchors.verticalCenter: parent.verticalCenter
            x: {
                if (!visible)
                    return 0;
                const item = appRepeater.itemAt(root.dragTargetIndex);
                return item ? item.mapToItem(shelf, item.width / 2, 0).x - 1 : 0;
            }

            Behavior on x {
                NumberAnimation {
                    duration: 90
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // Hover card above the dock.
    PanelWindow {
        id: tooltip
        visible: root.showTooltip
        screen: root.screen
        color: "transparent"
        anchors {
            bottom: true
            left: true
        }
        margins {
            bottom: root.dockHeight + 4
            left: {
                const maxLeft = Math.max(8, root.width - root.tooltipWidth - 8);
                return Math.max(8, Math.min(maxLeft, root.hoveredCenter - root.tooltipWidth / 2));
            }
        }
        implicitWidth: root.tooltipWidth
        implicitHeight: tooltipCard.height
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dotfiles-dock-tooltip"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            id: tooltipCard
            width: root.tooltipWidth
            height: tooltipColumn.implicitHeight + 22
            radius: 10
            color: Theme.base00
            border.width: 1
            border.color: root.tint(Theme.base05, 0.14)

            Column {
                id: tooltipColumn
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: 11
                }
                spacing: 5

                Text {
                    width: parent.width
                    text: root.tooltipDetails.title
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 12
                    font.bold: true
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: root.tooltipDetails.status
                    color: root.tooltipDetails.active ? Theme.base0D : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 10
                }

                Repeater {
                    model: root.tooltipDetails.lines

                    Text {
                        required property string modelData
                        width: tooltipColumn.width
                        text: "• " + modelData
                        color: root.tint(Theme.base05, 0.86)
                        font.family: Theme.font
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }

                Text {
                    width: parent.width
                    text: root.tooltipDetails.hint
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 9
                    wrapMode: Text.WordWrap
                    lineHeight: 1.1
                }
            }
        }
    }

    // Click-away scrim for the context menu.
    PanelWindow {
        id: menuScrim
        visible: root.visible && root.menuOpen && root.menuItem !== null
        screen: root.screen
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dotfiles-dock-menu-scrim"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.closeMenu()
        }
    }

    // Right-click app menu.
    PanelWindow {
        id: menuWindow
        visible: root.visible && root.menuOpen && root.menuItem !== null
        screen: root.screen
        color: "transparent"
        anchors {
            bottom: true
            left: true
        }
        margins {
            bottom: root.dockHeight + 6
            left: {
                const maxLeft = Math.max(8, root.width - root.menuWidth - 8);
                return Math.max(8, Math.min(maxLeft, root.menuCenter - root.menuWidth / 2));
            }
        }
        implicitWidth: root.menuWidth
        implicitHeight: menuCard.height
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dotfiles-dock-menu"
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onVisibleChanged: {
            if (visible)
                menuFocus.forceActiveFocus();
        }

        Rectangle {
            id: menuCard
            width: root.menuWidth
            height: menuColumn.implicitHeight + 12
            radius: 11
            color: Theme.base00
            border.width: 1
            border.color: root.tint(Theme.base0D, 0.4)

            Item {
                id: menuFocus
                anchors.fill: parent
                focus: true

                Keys.onEscapePressed: root.closeMenu()

                Column {
                    id: menuColumn
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                        margins: 6
                    }
                    spacing: 2

                    Repeater {
                        model: root.menuActions

                        Rectangle {
                            id: menuAction
                            required property var modelData

                            readonly property bool actionEnabled: modelData.enabled === true

                            width: menuColumn.width
                            height: 34
                            radius: 7
                            color: actionArea.containsMouse && menuAction.actionEnabled
                                ? root.tint(Theme.base05, 0.08) : "transparent"
                            opacity: menuAction.actionEnabled ? 1.0 : 0.38

                            Behavior on color {
                                ColorAnimation { duration: 100 }
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: menuAction.modelData.glyph
                                    color: Theme.base0D
                                    font.family: Theme.font
                                    font.pixelSize: 13
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 26
                                    text: menuAction.modelData.label
                                    color: Theme.base05
                                    font.family: Theme.font
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: actionArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: menuAction.actionEnabled
                                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (!menuAction.actionEnabled)
                                        return;
                                    if (menuAction.modelData.id === "pin") {
                                        if (root.menuItem && root.dockService)
                                            root.dockService.togglePin(root.menuItem.key);
                                    } else if (menuAction.modelData.id === "new") {
                                        if (root.menuItem && root.dockService)
                                            root.dockService.launchEntry(root.menuItem.entry);
                                    }
                                    root.closeMenu();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
