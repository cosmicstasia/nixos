// Top bar, one per screen. Hold SUPER while dragging any icon to move it
// between the left, centre and right sections; layout is saved in
// ~/.local/state/dotfiles/bar.json.
//   left:   workspaces (live via Quickshell.Hyprland; click to switch) and
//           the focused window's title
//   centre: clock (click for the calendar)
//   right:  now playing (click play/pause, right-click next), tray (chevron
//           toggles its icons), volume (click: audio menu, right-click:
//           mute, scroll adjusts), network (click: Wi-Fi menu, right-click:
//           nmtui), bluetooth (click: Bluetooth menu, right-click: bluetui),
//           AirPods (shown while connected, click: battery and listening
//           modes, right-click: cycle mode), Tailscale (click: Tailscale
//           menu, right-click: toggle), screen time (click: usage menu,
//           right-click: pause/resume), battery (click: battery menu,
//           laptops only), notifications bell (click: centre, right-click:
//           do not disturb), power menu, plus the weather widget and the
//           active-only status indicator strip (recording/REC is folded
//           into that strip). Hold SUPER while dragging any of these items
//           or an open tray icon to reorder it.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Wayland
import "services"

Scope {
    id: root

    readonly property string focusedTitle: Hyprland.activeToplevel ? Hyprland.activeToplevel.title : ""

    readonly property var sink: Pipewire.defaultAudioSink
    // The player to show: whichever is playing, else the first one.
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) || Mpris.players.values[0] || null

    PwObjectTracker {
        objects: [root.sink]
    }

    WallClock {
        id: clock
        step: 60000
    }

    IpcHandler {
        target: "clock"
        function resync(): void {
            clock.resync();
        }
    }

    // ---- small helpers ----------------------------------------------------
    // Whole notches scrolled since the last call. A touchpad sends many small
    // deltas, so they are saved up per widget; sideways scrolling is ignored.
    property var _wheel: ({})
    function wheelSteps(id, wheel) {
        const dy = wheel.angleDelta.y;
        if (dy === 0 || Math.abs(wheel.angleDelta.x) > Math.abs(dy))
            return 0;
        const now = Date.now();
        const last = root._wheel[id];
        const fresh = !last || now - last.at > 400 || (last.sum > 0) !== (dy > 0);
        const sum = (fresh ? 0 : last.sum) + dy;
        const steps = Math.trunc(sum / 120);
        root._wheel[id] = { at: now, sum: sum - steps * 120 };
        return steps;
    }
    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    component Glyph: Text {
        textFormat: Text.PlainText
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 15
        verticalAlignment: Text.AlignVCenter
    }
    component Label: Text {
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 13
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
    }
    // A clickable bar item with a hover highlight. Optional SUPER+drag
    // reordering: a short hyprctl query checks the compositor's Super key
    // state because an unfocused layer surface gets no modifier bits from
    // Wayland pointer events.
    component Chip: Rectangle {
        id: chip
        property alias hovered: area.containsMouse
        default property alias content: row.data
        property bool dragEnabled: false
        property bool dragging: false
        signal clicked(var mouse)
        signal scrolled(var wheel)
        signal dragStarted(real sceneX)
        signal dragMoved(real sceneX)
        signal dragEnded(real sceneX)
        signal dragCanceled()
        // Name of the panel this icon opens (see DetailPanel.qml).
        property string detail: ""
        readonly property string screenName: QsWindow.window && QsWindow.window.screen
            ? QsWindow.window.screen.name : ""
        readonly property real centerX: {
            let x = chip.width / 2;
            for (let item = chip; item; item = item.parent)
                x += item.x;
            return x;
        }
        Component.onCompleted: if (chip.detail !== "")
            Ui.registerDetailIcon(chip.detail, chip)
        Component.onDestruction: if (chip.detail !== "")
            Ui.unregisterDetailIcon(chip.detail, chip)
        implicitWidth: row.implicitWidth + 14
        implicitHeight: 22
        radius: 4
        color: hovered || (detail !== "" && Ui.detail === detail) ? Theme.base01 : "transparent"
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
        }
        MouseArea {
            id: area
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
                if (!chip.dragEnabled || dragCheckPending || draggingInternal)
                    return;
                if (dragCheck.running)
                    return;
                dragCheckPending = true;
                dragCheck.command = ["sh", "-c",
                    "dir=\"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr\"; sig=$(ls -t \"$dir\" | head -1); HYPRLAND_INSTANCE_SIGNATURE=$sig hyprctl repl 'return hl.is_key_down(133) or hl.is_key_down(134)'"];
                dragCheck.running = true;
            }
            onPressed: mouse => {
                suppressClick = false;
                pressTracking = chip.dragEnabled && mouse.button === Qt.LeftButton;
                movedPastThreshold = false;
                dragCheckPending = false;
                draggingInternal = false;
                pressX = mouse.x;
                pressY = mouse.y;
                const p = area.mapToItem(null, mouse.x, mouse.y);
                lastX = p.x;
                lastY = p.y;
            }
            onPositionChanged: mouse => {
                const p = area.mapToItem(null, mouse.x, mouse.y);
                lastX = p.x;
                lastY = p.y;
                if (!pressTracking)
                    return;
                if (draggingInternal) {
                    chip.dragMoved(p.x);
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
                const p = area.mapToItem(null, mouse.x, mouse.y);
                if (draggingInternal) {
                    draggingInternal = false;
                    chip.dragging = false;
                    chip.dragEnded(p.x);
                    suppressClick = true;
                }
                pressTracking = false;
                dragCheckPending = false;
            }
            onCanceled: {
                if (draggingInternal) {
                    draggingInternal = false;
                    chip.dragging = false;
                    chip.dragCanceled();
                }
                pressTracking = false;
                dragCheckPending = false;
            }
            onClicked: mouse => {
                if (suppressClick) {
                    suppressClick = false;
                    return;
                }
                chip.clicked(mouse);
            }
            onWheel: wheel => chip.scrolled(wheel)
        }
        Process {
            id: dragCheck
            running: false
            command: []
            stdout: StdioCollector {
                id: dragCheckOut
                waitForEnd: true
            }
            onExited: code => {
                if (!area.dragCheckPending)
                    return;
                area.dragCheckPending = false;
                const held = code === 0 && String(dragCheckOut.text || "").trim() === "true";
                if (held && area.pressTracking && !area.draggingInternal) {
                    area.draggingInternal = true;
                    chip.dragging = true;
                    chip.dragStarted(area.lastX);
                    chip.dragMoved(area.lastX);
                }
            }
        }
    }

    function run(cmd) {
        Quickshell.execDetached(cmd);
    }

    function volumeIcon() {
        if (!root.sink || !root.sink.audio)
            return "\u{f075f}";
        const v = root.sink.audio.volume;
        if (root.sink.audio.muted || v === 0)
            return "\u{f075f}";
        return v < 0.34 ? "\u{f057f}" : v < 0.67 ? "\u{f0580}" : "\u{f057e}";
    }

    function batteryIcon(frac, charging) {
        if (charging)
            return "\u{f0084}";
        const icons = ["\u{f008e}", "\u{f007a}", "\u{f007b}", "\u{f007c}", "\u{f007d}", "\u{f007e}", "\u{f007f}", "\u{f0080}", "\u{f0081}", "\u{f0082}", "\u{f0079}"];
        return icons[Math.max(0, Math.min(10, Math.round(frac * 10)))];
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: bar
            required property var modelData
            screen: modelData

            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: 34
            color: "transparent"
            WlrLayershell.namespace: "dotfiles-bar"

            // Hyprland blurs the backdrop; tint only the glass, not its contents.
            Rectangle {
                anchors.fill: parent
                color: root.tint(Theme.base00, 0.68)

                Rectangle {
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                    height: 1
                    color: root.tint(Theme.base05, 0.18)
                }
            }

            // "Keep awake" (quick settings): no idle lock / screen off while on.
            IdleInhibitor {
                window: bar
                enabled: Ui.caffeine
            }

            // ---- SUPER+drag reordering state -----------------------------
            property string widgetDragId: ""
            property string widgetDropSection: ""
            property int widgetDropIndex: -1
            property real widgetIndicatorX: 0

            function collectWidgetSlots(section) {
                const out = [];
                const reps = [
                    { repeater: leftRepeater, section: "left" },
                    { repeater: centerRepeater, section: "center" },
                    { repeater: rightRepeater, section: "right" }
                ];
                for (let r = 0; r < reps.length; r++) {
                    const entry = reps[r];
                    if (section && entry.section !== section)
                        continue;
                    const rep = entry.repeater;
                    if (!rep)
                        continue;
                    for (let i = 0; i < rep.count; i++) {
                        const slot = rep.itemAt(i);
                        if (!slot || !slot.visible)
                            continue;
                        const p = slot.mapToItem(null, 0, 0);
                        out.push({
                            id: slot.widgetId,
                            section: entry.section,
                            left: p.x,
                            right: p.x + slot.width,
                            center: p.x + slot.width / 2
                        });
                    }
                }
                out.sort(function (a, b) { return a.left - b.left; });
                return out;
            }

            function widgetTargetSection(sceneX) {
                const mid = bar.width / 2;
                let half = 150;
                const centerSlots = bar.collectWidgetSlots("center");
                if (centerSlots.length > 0) {
                    const left = centerSlots[0].left;
                    const right = centerSlots[centerSlots.length - 1].right;
                    half = Math.max(half, mid - left + 48, right - mid + 48);
                }
                if (Math.abs(sceneX - mid) <= half)
                    return "center";
                return sceneX < mid ? "left" : "right";
            }

            function beginWidgetDrag(id, sceneX) {
                bar.widgetDragId = id;
                bar.widgetDropSection = "";
                bar.widgetDropIndex = -1;
                bar.updateWidgetDrag(sceneX);
            }

            function updateWidgetDrag(sceneX) {
                if (bar.widgetDragId === "")
                    return;
                const section = bar.widgetTargetSection(sceneX);
                const slots = bar.collectWidgetSlots(section)
                    .filter(slot => slot.id !== bar.widgetDragId);
                const without = (BarState.sections[section] || [])
                    .filter(item => item !== bar.widgetDragId);
                let boundary = -1;
                for (let i = 0; i < slots.length; i++) {
                    if (sceneX < slots[i].center) {
                        boundary = i;
                        break;
                    }
                }
                let newIndex;
                let indicatorX;
                if (slots.length === 0) {
                    newIndex = without.length;
                    if (section === "left")
                        indicatorX = 14;
                    else if (section === "center")
                        indicatorX = bar.width / 2;
                    else
                        indicatorX = bar.width - 12;
                } else if (boundary < 0) {
                    const last = slots[slots.length - 1];
                    newIndex = without.indexOf(last.id) + 1;
                    indicatorX = last.right + 2;
                } else {
                    const first = slots[boundary];
                    newIndex = without.indexOf(first.id);
                    indicatorX = first.left - 2;
                }
                bar.widgetDropSection = section;
                bar.widgetIndicatorX = indicatorX;
                bar.widgetDropIndex = Math.max(0, newIndex);
            }

            function endWidgetDrag(sceneX) {
                const id = bar.widgetDragId;
                if (id === "")
                    return;
                bar.updateWidgetDrag(sceneX);
                const section = bar.widgetDropSection;
                const at = bar.widgetDropIndex;
                bar.cancelWidgetDrag();
                if (at < 0 || section === "")
                    return;
                // Defer the model update until after the pointer release handler finishes.
                Qt.callLater(function () { BarState.moveWidget(id, section, at); });
            }

            function cancelWidgetDrag() {
                bar.widgetDragId = "";
                bar.widgetDropSection = "";
                bar.widgetDropIndex = -1;
            }

            component WidgetChip: Chip {
                id: widgetChip
                property string widgetKey: ""
                dragEnabled: true
                onDragStarted: sceneX => bar.beginWidgetDrag(widgetKey, sceneX)
                onDragMoved: sceneX => bar.updateWidgetDrag(sceneX)
                onDragEnded: sceneX => bar.endWidgetDrag(sceneX)
                onDragCanceled: bar.cancelWidgetDrag()
            }

            component WidgetSlot: Item {
                id: widgetSlot
                required property string modelData
                property string section: ""
                readonly property string widgetId: modelData
                readonly property bool active: bar.widgetVisible(widgetId)
                readonly property var loadedItem: loader.item ? loader.item : pluginLoader.item

                visible: active
                width: active && loadedItem ? loadedItem.implicitWidth : 0
                height: 22
                opacity: bar.widgetDragId === widgetId ? 0.42 : 1
                Behavior on opacity { NumberAnimation { duration: 100 } }

                Loader {
                    id: loader
                    anchors.fill: parent
                    sourceComponent: bar.componentForWidget(widgetSlot.widgetId)
                }

                // Manifest plugins with kind "bar-widget" load lazily from
                // their entry point. Built-in bar widgets keep using the
                // components above, unchanged.
                Loader {
                    id: pluginLoader
                    anchors.fill: parent
                    active: widgetSlot.active
                        && bar.componentForWidget(widgetSlot.widgetId) === null
                        && PluginRegistry.isBarWidget(widgetSlot.widgetId)
                    source: active ? PluginRegistry.entryPointUrl(widgetSlot.widgetId, "bar-widget") : ""
                    asynchronous: true

                    onLoaded: {
                        if (!item)
                            return;
                        if ("pluginId" in item)
                            item.pluginId = widgetSlot.widgetId;
                        if ("moduleName" in item)
                            item.moduleName = widgetSlot.widgetId;
                        if ("bar" in item)
                            item.bar = bar;
                        if ("pluginHost" in item)
                            item.pluginHost = PluginRegistry.host;
                        if ("settings" in item)
                            item.settings = ShellConfig.settingsFor(widgetSlot.widgetId);
                        if ("manifest" in item)
                            item.manifest = PluginRegistry.manifestFor(widgetSlot.widgetId);
                        PluginRegistry.registerBarWidget(widgetSlot.widgetId, item);
                    }
                    Connections {
                        target: ShellConfig
                        function onRevisionChanged() {
                            if (pluginLoader.item && "settings" in pluginLoader.item)
                                pluginLoader.item.settings = ShellConfig.settingsFor(widgetSlot.widgetId);
                        }
                    }
                    Component.onDestruction: {
                        if (item)
                            PluginRegistry.unregisterBarWidget(widgetSlot.widgetId, item);
                    }
                }
            }

            component TrayIconChip: Chip {
                id: trayChip
                required property var modelData
                property var trayHost: null
                dragEnabled: true
                opacity: trayHost && trayHost.dragId === modelData.id ? 0.42 : 1
                Behavior on opacity { NumberAnimation { duration: 100 } }

                Image {
                    id: trayIcon
                    width: 16
                    height: 16
                    sourceSize.width: 16
                    sourceSize.height: 16
                    smooth: true
                    source: trayChip.modelData.icon
                }
                Glyph {
                    visible: trayIcon.status === Image.Error
                    text: "\u{f108}"
                    font.pixelSize: 13
                }
                onDragStarted: sceneX => {
                    if (trayHost)
                        trayHost.beginIconDrag(modelData.id, sceneX);
                }
                onDragMoved: sceneX => {
                    if (trayHost)
                        trayHost.updateIconDrag(sceneX);
                }
                onDragEnded: sceneX => {
                    if (trayHost)
                        trayHost.endIconDrag(sceneX);
                }
                onDragCanceled: {
                    if (trayHost)
                        trayHost.cancelIconDrag();
                }
                onClicked: mouse => {
                    if (mouse.button === Qt.MiddleButton) {
                        trayChip.modelData.secondaryActivate();
                    } else if (mouse.button === Qt.RightButton || trayChip.modelData.onlyMenu) {
                        if (trayChip.modelData.hasMenu && trayChip.modelData.menu) {
                            const p = trayChip.mapToItem(null, 0, 0);
                            Ui.openTrayMenu(
                                trayChip.modelData,
                                bar.screen,
                                p.x + trayChip.width,
                                bar.height + 4
                            );
                        } else if (mouse.button === Qt.LeftButton) {
                            trayChip.modelData.activate();
                        }
                    } else {
                        trayChip.modelData.activate();
                    }
                }
            }

            // System tray: a chevron toggles the collapsible drawer for unpinned
            // icons; pinned icons stay visible beside it. Right-click the
            // chevron to pin or hide icons. SUPER+drag reorders icons.
            component TrayBar: Item {
                id: trayBar
                readonly property var allTrayItems: BarState.sortedTrayItems(SystemTray.items.values)
                readonly property var drawerItems: allTrayItems.filter(it => !BarState.isTrayPinned(it.id) && !BarState.isTrayHidden(it.id))
                readonly property var pinnedItems: allTrayItems.filter(it => BarState.isTrayPinned(it.id) && !BarState.isTrayHidden(it.id))
                readonly property bool expanded: BarState.trayExpanded
                property string dragId: ""
                property int dropIndex: -1
                property real indicatorX: 0

                visible: allTrayItems.length > 0
                implicitWidth: trayRow.implicitWidth
                implicitHeight: 22
                width: implicitWidth
                height: 22

                function iconRects() {
                    const rects = [];
                    const reps = [trayIconRepeater, pinnedIconRepeater];
                    for (let r = 0; r < reps.length; r++) {
                        const rep = reps[r];
                        for (let i = 0; i < rep.count; i++) {
                            const slot = rep.itemAt(i);
                            if (!slot || !slot.visible || !slot.modelData)
                                continue;
                            const p = slot.mapToItem(null, 0, 0);
                            rects.push({
                                id: slot.modelData.id,
                                left: p.x,
                                right: p.x + slot.width,
                                center: p.x + slot.width / 2
                            });
                        }
                    }
                    rects.sort(function (a, b) { return a.left - b.left; });
                    return rects;
                }

                function beginIconDrag(id, sceneX) {
                    trayBar.dragId = id;
                    trayBar.dropIndex = -1;
                    trayBar.updateIconDrag(sceneX);
                }

                function updateIconDrag(sceneX) {
                    if (trayBar.dragId === "")
                        return;
                    const ids = trayBar.allTrayItems.map(item => item.id);
                    const without = ids.filter(itemId => itemId !== trayBar.dragId);
                    const rects = trayBar.iconRects().filter(rect => rect.id !== trayBar.dragId);
                    let boundary = -1;
                    for (let i = 0; i < rects.length; i++) {
                        if (sceneX < rects[i].center) {
                            boundary = i;
                            break;
                        }
                    }
                    let newIndex;
                    let indicatorSceneX;
                    if (rects.length === 0) {
                        newIndex = without.length;
                        const p = trayIconRow.mapToItem(null, 0, 0);
                        indicatorSceneX = p.x + trayIconRow.implicitWidth / 2;
                    } else if (boundary < 0) {
                        const last = rects[rects.length - 1];
                        newIndex = without.indexOf(last.id) + 1;
                        indicatorSceneX = last.right + 1;
                    } else {
                        const first = rects[boundary];
                        newIndex = without.indexOf(first.id);
                        indicatorSceneX = first.left - 1;
                    }
                    trayBar.dropIndex = Math.max(0, newIndex);
                    trayBar.indicatorX = trayBar.mapFromItem(null, indicatorSceneX, 0).x;
                }

                function endIconDrag(sceneX) {
                    const id = trayBar.dragId;
                    if (id === "")
                        return;
                    trayBar.updateIconDrag(sceneX);
                    const at = trayBar.dropIndex;
                    trayBar.cancelIconDrag();
                    if (at < 0)
                        return;
                    const next = trayBar.allTrayItems.map(item => item.id).filter(itemId => itemId !== id);
                    next.splice(Math.max(0, Math.min(at, next.length)), 0, id);
                    // Defer the model reset until after the pointer release handler finishes.
                    Qt.callLater(function () { BarState.setTrayOrder(next); });
                }

                function cancelIconDrag() {
                    trayBar.dragId = "";
                    trayBar.dropIndex = -1;
                }

                Row {
                    id: trayRow
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Item {
                        id: iconsClip
                        visible: trayBar.drawerItems.length > 0
                        width: trayBar.expanded ? trayIconRow.implicitWidth : 0
                        height: 22
                        clip: true
                        Behavior on width {
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }

                        Row {
                            id: trayIconRow
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            enabled: trayBar.expanded

                            Repeater {
                                id: trayIconRepeater
                                model: trayBar.drawerItems
                                TrayIconChip { trayHost: trayBar }
                            }
                        }
                    }

                    Row {
                        visible: trayBar.pinnedItems.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Repeater {
                            id: pinnedIconRepeater
                            model: trayBar.pinnedItems
                            TrayIconChip { trayHost: trayBar }
                        }
                    }

                    WidgetChip {
                        id: trayChevron
                        widgetKey: "tray"
                        detail: "tray-manage"

                        Glyph {
                            text: trayBar.expanded ? "\u{f054}" : "\u{f053}"
                            font.pixelSize: 11
                            color: Theme.base05
                        }
                        Label {
                            visible: !trayBar.expanded && trayBar.drawerItems.length > 0
                            text: trayBar.drawerItems.length
                            font.pixelSize: 11
                            color: Theme.base04
                        }
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton)
                                Ui.toggleDetail("tray-manage");
                            else
                                BarState.toggleTrayExpanded();
                        }
                    }
                }

                Rectangle {
                    visible: trayBar.dragId !== ""
                    x: Math.round(trayBar.indicatorX) - 1
                    y: 2
                    width: 2
                    height: 18
                    radius: 1
                    color: Theme.base0D
                    z: 5
                }
            }

            // ---- left: widgets anchored to the left edge -----------------
            Row {
                id: leftRow
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    id: leftRepeater
                    model: BarState.leftOrder
                    WidgetSlot { section: "left" }
                }
            }

            // ---- centre: widgets centred as a group ----------------------
            Row {
                id: centerRow
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Repeater {
                    id: centerRepeater
                    model: BarState.centerOrder
                    WidgetSlot { section: "center" }
                }
            }

            // ---- sections: reusable bar widgets ---------------------------
            // Widgets live in the left, centre or right section so SUPER+drag
            // can move them anywhere on the bar; BarState persists the layout.
            Component {
                id: nixosComponent
                WidgetChip {
                    widgetKey: "nixos"
                    detail: "nixos"
                    Glyph {
                        text: "\u{f313}"
                        font.pixelSize: 16
                        color: Ui.detail === "nixos" ? Theme.base0D : Theme.base05
                    }
                    onClicked: Ui.toggleDetail("nixos")
                }
            }

            Component {
                id: workspacesComponent
                Item {
                    implicitWidth: wsRow.implicitWidth
                    implicitHeight: 22

                    Row {
                        id: wsRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Repeater {
                            model: 9

                            Rectangle {
                                required property int index
                                readonly property int wsId: index + 1
                                readonly property var ws: Hyprland.workspaces.values.find(w => w.id === wsId)
                                readonly property var monitor: Hyprland.monitorFor(bar.screen)
                                readonly property bool active: monitor && monitor.activeWorkspace
                                    ? monitor.activeWorkspace.id === wsId : false
                                readonly property bool urgent: ws ? ws.urgent : false
                                readonly property bool occupied: ws !== undefined
                                width: 24
                                height: 20
                                radius: 4
                                color: active ? Theme.base0D : urgent ? Theme.base08 : tagArea.containsMouse ? Theme.base01 : "transparent"

                                Text {
                                    textFormat: Text.PlainText
                                    anchors.centerIn: parent
                                    text: wsId
                                    font.family: Theme.font
                                    font.pixelSize: 12
                                    font.bold: active
                                    color: active || urgent ? Theme.base00 : occupied ? Theme.base05 : Theme.base03
                                }
                                // occupied marker
                                Rectangle {
                                    visible: occupied && !active
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 10
                                    height: 2
                                    radius: 1
                                    color: Theme.base0D
                                }
                                MouseArea {
                                    id: tagArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: Hyprland.dispatch('hl.dsp.focus({ workspace = "' + wsId + '" })')
                                }
                            }
                        }
                    }
                }
            }

            Component {
                id: titleComponent
                Item {
                    implicitWidth: titleRow.implicitWidth
                    implicitHeight: 22

                    Row {
                        id: titleRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Item {
                            width: 8
                            height: 1
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, Math.min(280, bar.width / 4))
                            elide: Text.ElideRight
                            color: Theme.base04
                            text: root.focusedTitle
                        }
                    }
                }
            }

            Component {
                id: clockComponent
                WidgetChip {
                    widgetKey: "clock"
                    color: Ui.calendarOpen ? Theme.base01 : hovered ? Theme.base01 : "transparent"
                    Label {
                        font.bold: true
                        text: Qt.formatDateTime(clock.date, "ddd MMM d  h:mm AP")
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            root.run(["qs", "-c", "main", "ipc", "call", "plugins", "toggle", "world-clock"]);
                            return;
                        }
                        Ui.calendarOpen = !Ui.calendarOpen;
                    }
                }
            }

            Component {
                id: mediaComponent
                WidgetChip {
                    id: media
                    widgetKey: "media"
                    Timer { id: mediaCooldown; interval: 600 }
                    visible: root.player !== null && root.player.trackTitle !== ""
                    detail: "media"

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 16
                        height: 16
                        radius: 4
                        clip: true
                        color: "transparent"

                        Image {
                            id: barArt
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 32
                            sourceSize.height: 32
                            asynchronous: true
                            source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                        }
                        Glyph {
                            visible: barArt.status !== Image.Ready
                            anchors.centerIn: parent
                            text: root.player && root.player.isPlaying ? "\u{f03e4}" : "\u{f040a}"
                            color: Theme.base0B
                            font.pixelSize: 13
                        }
                    }

                    Label {
                        // Shrinks, then goes, before the bar's halves overlap.
                        visible: bar.mediaRoom >= 40
                        width: Math.min(implicitWidth, 220, Math.max(0, bar.mediaRoom))
                        elide: Text.ElideRight
                        text: root.player ? root.player.trackTitle + (root.player.trackArtist ? "  ·  " + root.player.trackArtist : "") : ""
                    }
                    onClicked: mouse => {
                        if (!root.player)
                            return;
                        if (mouse.button === Qt.RightButton)
                            Ui.toggleDetail("media");
                        else if (mouse.button === Qt.MiddleButton && root.player.canGoNext)
                            root.player.next();
                        else if (root.player.canTogglePlaying)
                            root.player.togglePlaying();
                    }
                    onScrolled: wheel => {
                        if (!root.player)
                            return;
                        // One track per flick, however long it is.
                        const steps = root.wheelSteps("media", wheel);
                        if (steps === 0 || mediaCooldown.running)
                            return;
                        mediaCooldown.restart();
                        if (steps > 0 && root.player.canGoPrevious)
                            root.player.previous();
                        else if (steps < 0 && root.player.canGoNext)
                            root.player.next();
                    }
                }
            }

            Component {
                id: trayComponent
                TrayBar {}
            }

            Component {
                id: volumeComponent
                WidgetChip {
                    widgetKey: "volume"
                    visible: root.sink !== null
                    detail: "audio"
                    Glyph {
                        text: root.volumeIcon()
                        color: root.sink && root.sink.audio && root.sink.audio.muted ? Theme.base03 : Theme.base05
                    }
                    Label {
                        text: root.sink && root.sink.audio ? Math.round(root.sink.audio.volume * 100) + "%" : ""
                    }
                    onClicked: mouse => {
                        if (!root.sink || !root.sink.audio)
                            return;
                        if (mouse.button === Qt.RightButton)
                            root.sink.audio.muted = !root.sink.audio.muted;
                        else
                            Ui.toggleDetail("audio");
                    }
                    onScrolled: wheel => {
                        if (!root.sink || !root.sink.audio)
                            return;
                        const steps = root.wheelSteps("volume", wheel);
                        if (steps === 0)
                            return;
                        const now = root.sink.audio.volume;
                        root.sink.audio.volume = Math.max(0, Math.min(Math.max(1, now), now + steps * 0.05));
                    }
                }
            }

            Component {
                id: networkComponent
                WidgetChip {
                    id: net
                    widgetKey: "network"
                    detail: "network"
                    readonly property var device: Networking.devices.values.find(d => d.connected) || null
                    readonly property var wifi: device && device.type === DeviceType.Wifi ? device.networks.values.find(n => n.connected) || null : null
                    Glyph {
                        text: !net.device ? "\u{f092e}" : net.device.type === DeviceType.Wired ? "\u{f0200}" : !net.wifi ? "\u{f092f}" : ["\u{f091f}", "\u{f0922}", "\u{f0925}", "\u{f0928}"][Math.min(3, Math.floor(net.wifi.signalStrength * 4))]
                        color: net.device ? Theme.base05 : Theme.base03
                    }
                    onClicked: mouse => mouse.button === Qt.RightButton ? AppLaunch.run(["ghostty", "-e", "nmtui"]) : Ui.toggleDetail("network")
                }
            }

            Component {
                id: bluetoothComponent
                WidgetChip {
                    id: bt
                    widgetKey: "bluetooth"
                    visible: Bluetooth.defaultAdapter !== null
                    detail: "bluetooth"
                    readonly property int connected: Bluetooth.devices.values.filter(d => d.connected).length
                    Glyph {
                        text: !Bluetooth.defaultAdapter || !Bluetooth.defaultAdapter.enabled ? "\u{f00b2}" : bt.connected > 0 ? "\u{f00b1}" : "\u{f00af}"
                        color: Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled ? Theme.base05 : Theme.base03
                    }
                    Label {
                        visible: bt.connected > 0
                        text: bt.connected
                    }
                    onClicked: mouse => mouse.button === Qt.RightButton ? AppLaunch.run(["ghostty", "-e", "bluetui"]) : Ui.toggleDetail("bluetooth")
                }
            }

            Component {
                id: podsComponent
                WidgetChip {
                    id: podsChip
                    widgetKey: "pods"
                    visible: PodsState.available
                    detail: "pods"
                    PodsIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 15
                        color: PodsState.lowBattery ? Theme.base08
                            : PodsState.hasAirPods ? Theme.base05 : Theme.base03
                        variant: PodsState.variant
                    }
                    Label {
                        visible: PodsState.lowestLevel >= 0
                        text: PodsState.lowestLevel + "%"
                        color: PodsState.lowBattery ? Theme.base08 : Theme.base05
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            PodsState.cycleNoiseMode();
                        else
                            Ui.toggleDetail("pods");
                    }
                }
            }

            Component {
                id: tailscaleComponent
                WidgetChip {
                    id: tailscale
                    widgetKey: "tailscale"
                    visible: TailscaleState.installed
                    detail: "tailscale"
                    TailscaleIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 15
                        color: TailscaleState.isActive ? Theme.base05 : Theme.base03
                        crossed: !TailscaleState.isActive
                        warning: TailscaleState.needsLogin
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            TailscaleState.toggle();
                        else
                            Ui.toggleDetail("tailscale");
                    }
                }
            }

            Component {
                id: screentimeComponent
                WidgetChip {
                    id: stChip
                    widgetKey: "screentime"
                    readonly property bool overGoal: ScreenTimeState.goalMinutes > 0 &&
                        ScreenTimeState.todaySeconds > ScreenTimeState.goalMinutes * 60
                    detail: "screentime"
                    Glyph {
                        text: ScreenTimeState.paused ? "\u{f03e4}" : "\u{f051b}"
                        color: ScreenTimeState.paused ? Theme.base03
                            : stChip.overGoal ? Theme.base09 : Theme.base05
                        font.pixelSize: 13
                    }
                    Label {
                        text: ScreenTimeState.formatShort(ScreenTimeState.todaySeconds)
                        color: ScreenTimeState.paused ? Theme.base03
                            : stChip.overGoal ? Theme.base09 : Theme.base05
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            ScreenTimeState.togglePaused();
                        else
                            Ui.toggleDetail("screentime");
                    }
                }
            }

            Component {
                id: batteryComponent
                WidgetChip {
                    id: battery
                    widgetKey: "battery"
                    detail: "battery"
                    readonly property var dev: UPower.displayDevice
                    readonly property real frac: dev ? (dev.percentage > 1 ? dev.percentage / 100 : dev.percentage) : 0
                    readonly property bool charging: dev && dev.state === UPowerDeviceState.Charging
                    visible: dev !== null && dev.isLaptopBattery
                    Glyph {
                        text: root.batteryIcon(battery.frac, battery.charging)
                        color: battery.frac < 0.15 && !battery.charging ? Theme.base08 : Theme.base05
                    }
                    Label {
                        text: Math.round(battery.frac * 100) + "%"
                    }
                    onClicked: Ui.toggleDetail("battery")
                }
            }

            Component {
                id: notificationsComponent
                WidgetChip {
                    widgetKey: "notifications"
                    Glyph {
                        text: NotifState.dnd ? "\u{f009b}" : "\u{f009a}"
                        color: NotifState.dnd ? Theme.base03 : NotifState.unread > 0 ? Theme.base0A : Theme.base05
                    }
                    Label {
                        visible: NotifState.unread > 0
                        text: NotifState.unread
                        color: Theme.base0A
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            NotifState.dnd = !NotifState.dnd;
                        else
                            NotifState.centerOpen = !NotifState.centerOpen;
                    }
                }
            }

            Component {
                id: powerComponent
                WidgetChip {
                    widgetKey: "power"
                    Glyph {
                        text: "\u{f0425}"
                        color: Theme.base08
                    }
                    onClicked: root.run(["qs", "-c", "main", "ipc", "call", "power", "toggle"])
                }
            }

            function componentForWidget(id) {
                switch (id) {
                case "nixos": return nixosComponent;
                case "workspaces": return workspacesComponent;
                case "title": return titleComponent;
                case "clock": return clockComponent;
                case "media": return mediaComponent;
                case "tray": return trayComponent;
                case "volume": return volumeComponent;
                case "network": return networkComponent;
                case "bluetooth": return bluetoothComponent;
                case "pods": return podsComponent;
                case "tailscale": return tailscaleComponent;
                case "screentime": return screentimeComponent;
                case "battery": return batteryComponent;
                case "notifications": return notificationsComponent;
                case "power": return powerComponent;
                }
                return null;
            }

            // Kept outside the loaded item so hiding a slot never creates a
            // visibility binding loop through its Loader.
            function widgetVisible(id) {
                // disabledPlugins hides a widget unless plugins[] explicitly
                // force-enables it (the same precedence as PluginRegistry).
                if (ShellConfig.isDisabled(id) && !ShellConfig.isListed(id))
                    return false;
                // The old standalone REC slot is folded into the indicators
                // strip; keep saved bar.json layouts harmless.
                if (id === "recording")
                    return false;
                if (bar.componentForWidget(id) === null)
                    return PluginRegistry.isBarWidget(id) && PluginRegistry.isEnabled(id);
                switch (id) {
                case "nixos":
                case "workspaces":
                case "title":
                case "clock":
                    return true;
                case "media": return root.player !== null && root.player.trackTitle !== "";
                case "tray": return SystemTray.items.values.length > 0;
                case "volume": return root.sink !== null;
                case "bluetooth": return Bluetooth.defaultAdapter !== null;
                case "pods": return PodsState.available;
                case "tailscale": return TailscaleState.installed;
                case "screentime": return true;
                case "battery": {
                    const dev = UPower.displayDevice;
                    return dev !== null && dev.isLaptopBattery;
                }
                default: return id === "network" || id === "notifications" || id === "power";
                }
            }

            // Space for the track title once everything else on the right side
            // has its place. Leaves out the media slot itself, whose width
            // depends on this.
            readonly property real mediaRoom: {
                if (BarState.rightOrder.indexOf("media") === -1)
                    return 220;
                let used = 0;
                for (let i = 0; i < rightRepeater.count; i++) {
                    const slot = rightRepeater.itemAt(i);
                    if (slot && slot.visible && slot.widgetId !== "media")
                        used += slot.width + rightRow.spacing;
                }
                return bar.width / 2 - centerRow.width / 2 - used - 12 - 60;
            }

            Row {
                id: rightRow
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Repeater {
                    id: rightRepeater
                    model: BarState.rightOrder
                    WidgetSlot { section: "right" }
                }
            }

            // Insertion marker while dragging any bar widget.
            Rectangle {
                visible: bar.widgetDragId !== "" && bar.widgetDropIndex >= 0
                x: Math.round(bar.widgetIndicatorX) - 1
                y: 6
                width: 2
                height: 22
                radius: 1
                color: Theme.base0D
                z: 10
            }
        }
    }
}
