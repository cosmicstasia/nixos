import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "DockModel.js" as DockModel

// One screen's dock. Mapped only while this screen is on a workspace that has
// one, so a session with the tiled dock turned off holds no live layer surface
// and dmabuf swapchain on its tiled workspaces. Under a fullscreen window it
// stays mapped and as it was, since the compositor keeps it out of sight:
// mapping it again would bring the dock in several frames late on the way
// back to a workspace that shows it.
PanelWindow {
  id: window
  visible: window.present

  property var dock: null

  readonly property string position: dock ? dock.position : "bottom"
  readonly property bool vertical: dock ? dock.vertical : false
  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property int workspaceId: workspace ? workspace.id : -1
  // The most fullscreen window on the workspace, as Hyprland counts it: 1 is
  // maximized, and 2 or 3 fullscreen.
  readonly property int fullscreenMode: currentFullscreenMode()

  function currentFullscreenMode() {
    var mode = 0
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
      var ipc = toplevel.lastIpcObject
      mode = Math.max(mode, ipc && ipc.fullscreen ? ipc.fullscreen : 0)
    }
    return mode
  }

  // Whether a fullscreen window is over the dock, worked out afresh: asked in
  // the middle of a switch of workspace, the properties above may not have
  // caught up with it yet.
  function covered() {
    return currentFullscreenMode() >= 2
  }
  // Whether the workspace has a window on it. One minimized to the dock waits
  // on a workspace of its own, so it does not count.
  readonly property bool occupied: {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
    }
    return false
  }
  // An auto dock is glassy once its workspace has a window, and clear on
  // the wallpaper of an empty one.
  readonly property bool glassy: !!dock && (dock.background === "glassy" || (dock.background === "auto" && occupied))
  readonly property bool present: !!dock && dock.visibility !== "off" && !!workspace
  readonly property bool shown: present && fullscreenMode < 2
  // A hidden dock waits off screen until the pointer reaches its edge, and
  // stays while the pointer, a menu, or a drag still needs it. As it comes, the
  // dock stays out on an empty workspace, where it is the way to start
  // something, and hides once the workspace has a window. It can also be set to
  // stay out always or to hide always. One that stays out does so beside a
  // maximized window too: its strip is reserved, and would only stand empty.
  readonly property bool autohide: !!dock && (dock.visibility === "hidden" || (fullscreenMode === 1 && dock.visibility !== "always") || (dock.visibility === "first-app" && occupied))
  property bool revealed: false
  readonly property bool menuOpen: menuItem !== null || settingsMenu || placeMenu !== "" || stackOpen
  // The right-click menu of "downloads" or "trash", and the open stack.
  property string placeMenu: ""
  property bool stackOpen: false
  // Emptying the Trash cannot be undone, so it takes a second click.
  property bool emptyArmed: false
  // What is being held over: an app's key, "trash", or nothing.
  property string dropKey: ""
  readonly property bool tucked: autohide && !(revealed || menuOpen || hintKey !== "" || dragging || resizing || movingDock || holdOpen || insertIndex >= 0)
  readonly property bool contentShown: shown && !tucked
  // Reserve the dock's strip on its edge while it is meant to be out, so tiled
  // windows sit above it instead of underneath. Auto-hidden docks reserve
  // nothing until they are called out.
  readonly property bool reserveSpace: !!dock && (dock.visibility === "always"
    || (dock.visibility === "first-app" && !occupied))

  readonly property int gap: DockStyle.spacing.sm
  // Smaller than asked for when the dock would outgrow the screen.
  readonly property int iconSize: DockModel.fitIcon(dock ? dock.iconSize : 44,
    (vertical ? (screen ? screen.height : 1080) - DockStyle.space(80) : (screen ? screen.width : 1920)) - DockStyle.space(60), slotCount, iconInset)
  // The apps button, the apps, the minimized windows, Downloads and the Trash.
  readonly property int slotCount: 1 + (dock ? dock.items.length + dock.minimizedWindows.length + (dock.places ? 2 : 0) : 0)
  // Each slot includes the gap at the screen edge. These offsets keep the
  // icons and shelf inset when the extra space comes before them.
  readonly property int iconInset: DockStyle.space(8)
  readonly property int slotSize: iconSize + iconInset * 2
  readonly property int leftInset: position === "left" ? gap : 0
  readonly property int topInset: position === "top" ? gap : 0
  // How much the icon under the pointer grows, in pixels.
  readonly property real magnification: !dock || dock.magnification === "off" ? 0
    : Math.round(iconSize * (dock.magnification === "large" ? 1 : 0.6))
  // The surface keeps room for the largest dock, so that resizing one does not
  // resize the surface under the pointer doing it.
  readonly property int largestSlot: DockStyle.space(80) + iconInset * 2
  // Room inward of the dock for its menus and previews. The tallest menu is
  // that of an app with several windows and actions of its own.
  readonly property int popupRoom: DockStyle.space(80) + DockStyle.spacing.popupRowHeight * 15 + DockStyle.spacing.sm * 2 + DockStyle.normalBorderWidth * 2 + gap * 2
  // A submenu opens beside the menu, which a vertical dock needs the width for.
  // It is as wide as the widest choice any of the submenus holds, so none is
  // clipped by the window, and the window does not resize as one opens.
  readonly property int submenuRoom: Math.max(DockStyle.space(140), Math.ceil(submenu.widestOf(false))) + DockStyle.spacing.sm * 2 + DockStyle.normalBorderWidth * 2 + gap
  // Icons pop away from the screen edge.
  readonly property int popOrigin: position === "top" ? Item.Top
    : position === "left" ? Item.Left
    : position === "right" ? Item.Right
    : Item.Bottom

  // The app being dragged along the dock, how far the pointer has taken it,
  // and the slot it would land in.
  property int dragIndex: -1
  property int dropIndex: -1
  property real dragOffset: 0
  readonly property bool dragging: dragIndex >= 0
  // Off while a drop resets the slots: they snap to where the reorder puts
  // them rather than sliding back from where they stepped aside. Set before
  // the drag state changes, so the slots never see the reset animated.
  property bool animateShifts: true
  // After a drop the slots have moved under a pointer that has not, so what
  // they think is hovered is stale until it moves again.
  property bool hoverStale: false
  property point dropPoint
  // Where an app dragged in from the app grid would land, or -1.
  property int insertIndex: -1
  // Where a minimized window is shown, on the screen, or null when the dock is
  // out of sight.
  function parkedRect(address) {
    if (!window.contentShown) return null
    for (var i = 0; i < minimizedRepeater.count; i++) {
      var slot = minimizedRepeater.itemAt(i)
      if (!slot || window.dock.fullAddress(slot.modelData) !== address) continue
      var at = window.origin()
      var point = slot.mapToItem(window.contentItem, window.leftInset + window.iconInset + slot.spreadX, window.topInset + window.iconInset + slot.spreadY)
      return Qt.rect(at.x + point.x, at.y + point.y, window.iconSize, window.iconSize)
    }
    return null
  }

  // How far the dragged app has been pulled away from the edge, and whether
  // letting go there takes it out of the dock.
  property real dragLift: 0
  readonly property bool unpinning: dragging && dragLift > slotSize * 1.1 && !!dragItem && dragItem.pinned
  readonly property var dragItem: {
    if (dragIndex < 0 || !dock) return null
    var item = dock.items[dragIndex]
    return item ? item : null
  }
  // The apps button dragged toward another screen edge moves the dock there,
  // to any edge but the bar's.
  property bool movingDock: false
  // A divider being dragged to resize the dock.
  property bool resizing: false
  // A dock that has just moved stays out a moment, auto-hide or not, so it is
  // seen to have arrived rather than vanishing as it lands.
  property bool holdOpen: false

  function holdOpenBriefly() {
    window.holdOpen = true
    holdTimer.restart()
  }

  // A move asked for here: by the drag or the Position menu. The saved
  // position lands a moment later, so the dock is held open from the request
  // and again from its arrival. A position that arrives unasked, as the saved
  // one does at startup, holds nothing open.
  property bool moveRequested: false

  function moveTo(edge) {
    window.moveRequested = true
    window.holdOpenBriefly()
    if (window.dock) window.dock.setDockPosition(edge)
  }

  onPositionChanged: {
    if (!window.moveRequested) return
    window.moveRequested = false
    window.holdOpenBriefly()
  }

  Timer {
    id: holdTimer
    interval: 1000
    onTriggered: {
      window.holdOpen = false
      if (window.autohide) hideTimer.restart()
    }
  }

  // The edge the pointer is nearest while the dock is dragged, shown by the
  // outline that previews the move.
  function trackMove(point) {
    if (!window.dock) return
    window.dock.moveScreen = window.screen
    window.dock.moveLength = window.vertical ? body.height : body.width
    window.dock.moveThickness = window.slotSize
    window.dock.moveEdge = DockModel.nearestEdge(point.x, point.y, window.screen.width, window.screen.height, window.barEdge)
  }

  function endMove() {
    window.movingDock = false
    if (!window.dock) return
    window.dock.moveEdge = ""
    window.dock.moveScreen = null
  }
  // The top bar's edge, which the dock keeps off.
  readonly property string barEdge: "top"

  // Where this window sits on its screen, which a point from the app grid's
  // fullscreen surface is given in: against its edge, clear of the space
  // other surfaces such as the bar reserve. Hyprland lists that space as
  // left, top, right, bottom.
  function origin() {
    var reserved = monitor && monitor.lastIpcObject && monitor.lastIpcObject.reserved ? monitor.lastIpcObject.reserved : [0, 0, 0, 0]
    var left = reserved[0] || 0, top = reserved[1] || 0, right = reserved[2] || 0, bottom = reserved[3] || 0
    // monitor.reserved includes this dock's own exclusive strip; the surface
    // itself still sits against its edge, so leave the own strip out here.
    var own = Math.max(0, Number(window.exclusiveZone) || 0)
    if (own > 0) {
      if (window.position === "left") left = Math.max(0, left - own)
      else if (window.position === "right") right = Math.max(0, right - own)
      else if (window.position === "top") top = Math.max(0, top - own)
      else bottom = Math.max(0, bottom - own)
    }
    var x = window.position === "right" ? screen.width - right - window.width : left
    var y = window.position === "bottom" ? screen.height - bottom - window.height : top
    return Qt.point(x, y)
  }

  // An app from the app grid lands where the pointer is, once it is over the
  // dock or close to it on the inward side.
  function moveExternalDrag(screenX, screenY) {
    var at = window.origin()
    var point = Qt.point(screenX - at.x - body.x, screenY - at.y - body.y)
    var reach = window.slotSize
    var along = window.vertical ? point.y : point.x
    var across = window.vertical ? point.x : point.y
    var length = window.vertical ? body.height : body.width
    var depth = window.vertical ? body.width : body.height
    var near = along >= -window.slotSize && along <= length + window.slotSize && across >= -reach && across <= depth + reach
    if (window.shown && window.autohide && near) window.revealed = true
    window.insertIndex = window.shown && near ? window.slotIndexAt(point) : -1
  }

  function dropExternalDrag(screenX, screenY, key) {
    window.moveExternalDrag(screenX, screenY)
    window.settleShifts()
    if (window.insertIndex >= 0 && key && window.dock) window.dock.pinAt(key, window.insertIndex)
    window.endExternalDrag()
  }

  function endExternalDrag() {
    window.insertIndex = -1
    if (window.autohide) hideTimer.restart()
  }

  // The slot a point along the dock falls before, counting from the first app,
  // which comes after the apps button.
  function slotIndexAt(point) {
    var along = window.vertical ? point.y : point.x
    var first = window.slotSize
    var count = window.dock ? window.dock.itemModel.count : 0
    return Math.max(0, Math.min(count, Math.round((along - first) / window.slotSize)))
  }
  // The app whose menu is open, looked up afresh as its windows come and go, so
  // the menu never offers to quit one that has already closed.
  property string menuKey: ""
  readonly property var menuItem: menuKey && dock ? dock.itemFor(menuKey) : null
  property Item menuSlot: null
  // The apps button's menu: where the dock sits, when the dock is out, and how
  // its shelf is drawn. Each opens its choices in a submenu beside it, on
  // hover as a menu bar's do, or on a click.
  property bool settingsMenu: false
  property string openSubmenu: ""
  // Whether the submenu opens on the near side of the menu, for the rows'
  // marks to point that way.
  readonly property bool submenuBefore: submenu.x < menu.x

  onShownChanged: {
    if (shown) return
    closeMenu()
    closeHint()
    endMove()
    window.revealed = false
  }
  function openMenu(item, slot) {
    window.closeMenu()
    window.menuKey = item ? item.key : ""
    window.menuSlot = slot
  }

  function openPlaceMenu(place, slot) {
    window.closeMenu()
    window.placeMenu = place
    window.menuSlot = slot
  }

  function openStack(slot) {
    window.closeMenu()
    window.stackOpen = true
    window.menuSlot = slot
  }

  function openSettingsMenu(slot) {
    window.closeMenu()
    window.settingsMenu = true
    window.menuSlot = slot
  }

  function settleShifts() {
    window.animateShifts = false
    Qt.callLater(function() { window.animateShifts = true })
  }

  function endDrag() {
    window.settleShifts()
    window.hoverStale = true
    window.dragIndex = -1
    window.dropIndex = -1
    window.dragOffset = 0
    window.dragLift = 0
  }

  // The app whose name and windows are shown above the dock. It opens after a
  // moment, follows the pointer from app to app, and stays while the pointer is
  // on it.
  property string hintKey: ""
  property Item hintSlot: null
  property string wantedKey: ""
  property Item wantedSlot: null
  readonly property string appsKey: "\u0000apps"
  readonly property var hintItem: hintKey && dock ? dock.itemFor(hintKey) : null
  // The name comes at once, the pictures once the pointer has settled on the
  // app; from then on they follow it.
  property bool picturesDue: false
  readonly property var hintWindows: hintItem && picturesDue ? hintItem.windows : []

  function wantHint(key, slot) {
    if (window.menuOpen || window.dragging || window.movingDock || window.resizing) return
    window.wantedKey = key
    window.wantedSlot = slot
    hintLeave.stop()
    if (window.hintKey !== "") window.showHint()
    else hintDelay.restart()
  }

  function showHint() {
    window.hintSlot = window.wantedSlot
    window.hintKey = window.wantedSlot ? window.wantedKey : ""
    if (!window.picturesDue) pictureDelay.restart()
  }

  // Entering one icon can be reported before leaving the last.
  function leaveHint(key) {
    if (window.wantedKey !== key) return
    hintDelay.stop()
    hintLeave.restart()
  }

  function closeHint() {
    hintDelay.stop()
    hintLeave.stop()
    pictureDelay.stop()
    window.picturesDue = false
    window.hintKey = ""
    window.hintSlot = null
    if (window.autohide) hideTimer.restart()
  }

  onHintSlotChanged: if (!window.hintSlot && window.hintKey !== "") window.closeHint()
  onMenuOpenChanged: if (window.menuOpen) window.closeHint()

  Timer {
    id: pictureDelay
    interval: 450
    onTriggered: window.picturesDue = true
  }

  Timer {
    id: hintDelay
    interval: 120
    onTriggered: window.showHint()
  }

  Timer {
    id: hintLeave
    // Long enough to cross from the icon to its previews.
    interval: 220
    onTriggered: if (!hintHover.hovered) window.closeHint()
  }

  // The app under an open menu, or being dragged, can go away at any time.
  onMenuSlotChanged: if (!window.menuSlot && window.menuOpen) window.closeMenu()
  Connections {
    target: window.dock ? window.dock.itemModel : null
    function onCountChanged() { if (window.dragging) window.endDrag() }
  }

  function closeMenu() {
    window.menuKey = ""
    window.settingsMenu = false
    window.openSubmenu = ""
    window.placeMenu = ""
    window.stackOpen = false
    window.emptyArmed = false
    window.menuSlot = null
    if (window.autohide) hideTimer.restart()
  }

  // Places the menu inward of the dock, centered on a slot.
  function popupX(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, slot.width / 2, 0).x
    if (window.position === "left") return body.x + body.width + window.gap
    if (window.position === "right") return body.x - window.gap - popup.width
    return Math.max(window.gap, Math.min(window.width - popup.width - window.gap, center - popup.width / 2))
  }

  // A submenu sits beside the menu, away from the dock, with its first row
  // level with the row that opened it, as far as the room inward of the dock
  // allows. It overlaps the menu by a border, as macOS's do, so the two share
  // one edge rather than standing a sliver apart.
  function submenuX(popup) {
    var after = menu.x + menu.width - DockStyle.normalBorderWidth
    var before = menu.x - popup.width + DockStyle.normalBorderWidth
    if (window.position === "left") return after
    if (window.position === "right") return before
    return after + popup.width <= window.width - window.gap ? after : before
  }

  function submenuY(row, popup) {
    if (!row) return 0
    var top = menu.y + menuColumn.y + row.y - popup.contentTopInset
    var low = window.position === "top" ? body.y + body.height + window.gap : window.gap
    var high = window.position === "bottom" ? body.y - window.gap - popup.height : window.height - popup.height - window.gap
    return Math.max(low, Math.min(high, top))
  }

  function popupY(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, 0, slot.height / 2).y
    if (window.position === "top") return body.y + body.height + window.gap
    if (window.position === "bottom") return body.y - window.gap - popup.height
    return Math.max(window.gap, Math.min(window.height - popup.height - window.gap, center - popup.height / 2))
  }

  color: "transparent"
  WlrLayershell.namespace: "dotfiles-dock"
  WlrLayershell.layer: WlrLayer.Top
  // Only while a menu or the stack is open, for Escape.
  WlrLayershell.keyboardFocus: menuOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
  // The dock surface reaches inward for its menus, so only the shelf strip is
  // reserved. Tiled windows then stay above the dock, clear of the top bar.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: window.reserveSpace ? window.gap + window.slotSize : 0

  anchors {
    top: window.position !== "bottom"
    bottom: window.position !== "top"
    left: window.position !== "right"
    right: window.position !== "left"
  }

  implicitWidth: window.vertical ? window.gap + window.largestSlot + window.popupRoom + window.submenuRoom : 0
  implicitHeight: window.vertical ? 0 : window.gap + window.largestSlot + window.popupRoom

  mask: Region {
    item: window.contentShown ? reach : null
    Region { item: stack.visible ? stack : null }

    Region { item: window.shown && window.autohide ? edgeTrigger : null }
    Region { item: menu.visible ? menu : null }
    Region { item: submenu.visible ? submenu : null }
    Region { item: hint.visible ? hintReach : null }
  }

  onAutohideChanged: window.revealed = false

  Timer {
    id: hideTimer
    // Long enough to cross a gap between the edge and the icons, no longer.
    interval: 150
    onTriggered: {
      if (!bodyHover.hovered && !edgeHover.hovered && window.dropKey === "" && !window.menuOpen && window.hintKey === "" && !window.dragging && !window.movingDock && !window.resizing && !window.holdOpen) window.revealed = false
    }
  }

  // The zone that brings an auto-hidden dock back and keeps it out. Tucked, it
  // is a strip along the screen edge, running past both ends of the dock so a
  // pointer aimed at the last icon still lands in it. Out, it reaches around
  // the dock by half its depth, so a pointer straying just off the icons does
  // not send the dock away.
  Item {
    id: edgeTrigger

    readonly property int margin: Math.round((window.slotSize + window.gap) / 2)
    readonly property int depth: window.tucked ? DockStyle.space(2) : window.gap + window.slotSize + margin
    readonly property int length: (window.vertical ? body.height : body.width) + margin * 2

    x: window.position === "left" ? 0 : window.position === "right" ? window.width - depth : body.x - margin
    y: window.position === "top" ? 0 : window.position === "bottom" ? window.height - depth : body.y - margin
    width: window.vertical ? depth : length
    height: window.vertical ? length : depth

    // Files dragged to the edge call the dock out as the pointer does.
    DropArea {
      anchors.fill: parent
      onEntered: window.revealed = true
      onExited: hideTimer.restart()
    }

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) window.revealed = true
        else hideTimer.restart()
      }
    }
  }

  Item {
    focus: true
    Keys.onEscapePressed: window.closeMenu()
  }

  HyprlandFocusGrab {
    active: window.menuOpen
    windows: [window]
    onCleared: window.closeMenu()
  }

  // A glassy dock stands its icons on a see-through shelf of the theme's
  // background, which Hyprland blurs behind (the dock-glassy toggle, as for a
  // glassy bar); a clear one leaves them bare on whatever is under them. An
  // auto dock goes by its workspace having a window and not by what the
  // dock is over: any choice made by that was wrong on some window.
  //
  // The shelf belongs to the dock, and slides and dims with it. It wraps the
  // icons and not the slots the icons sit in, so it stands clear
  // of the screen edge, with more room past the ends than across: equal
  // room looks tighter at the ends, where the icons' own shapes fall away.
  Rectangle {
    readonly property int past: DockStyle.spacing.xs
    // Longer while the icons swell, by as much as they do.
    readonly property real before: past + (body.wave ? body.wave.before : 0)
    readonly property real after: past + (body.wave ? body.wave.after : 0)

    id: shelf

    // The window that makes an auto dock glassy can also send the dock
    // off, and the shelf would flash onto it as it left. A dock on its way out
    // stays as it was, and has the shelf the next time it comes. Asked once
    // everything the window changes has settled, in whichever order the
    // bindings update.
    property bool on: false
    readonly property bool leaving: window.tucked && body.tuck < body.tuckTarget

    function place() {
      if (!(window.glassy && leaving)) on = window.glassy
    }

    onLeavingChanged: place()
    Component.onCompleted: place()

    Connections {
      target: window
      function onGlassyChanged() { Qt.callLater(shelf.place) }
    }

    visible: on && window.present && body.tuck < window.slotSize + window.gap
    opacity: body.opacity
    // Glass: lit from above, over the blur.
    gradient: Gradient {
      GradientStop { position: 0; color: DockStyle.alpha(Qt.tint(DockColors.background, DockStyle.alpha(DockColors.foreground, 0.12)), 0.6) }
      GradientStop { position: 1; color: DockStyle.alpha(DockColors.background, 0.6) }
    }
    border.width: DockStyle.normalBorderWidth
    border.color: DockStyle.alpha(DockColors.foreground, 0.2)
    radius: Math.round(window.slotSize * 0.3)
    x: window.vertical ? body.x + window.leftInset : body.x + body.nudge - before
    y: window.vertical ? body.y + body.nudge - before : body.y + window.topInset
    width: window.vertical ? window.slotSize : body.width - body.nudge * 2 + before + after
    height: window.vertical ? body.height - body.nudge * 2 + before + after : window.slotSize
  }

  // Where the dock takes the pointer: the strip, and as far inward as an icon
  // has grown.
  Item {
    id: reach
    readonly property real more: body.swell > 0 ? window.magnification : 0
    x: body.x - (window.position === "right" ? more : 0)
    y: body.y - (window.position === "bottom" ? more : 0)
    width: body.width + (window.vertical ? more : 0)
    height: body.height + (window.vertical ? 0 : more)
  }

  Item {
    id: body

    // Dimmed while the dock is being dragged to another edge.
    opacity: window.movingDock ? 0.45 : 1
    Behavior on opacity { NumberAnimation { duration: DockStyle.duration(120); easing.type: Easing.OutCubic } }

    // The strip keeps its order in every language, like the bar: drags and
    // drops reckon slots along x from the first app. Only the menu mirrors.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    width: slots.implicitWidth
    height: slots.implicitHeight
    // How far the dock is tucked past its edge. Auto-hide slides it, but only
    // on the workspace it was already out on: a dock that was not shown, or
    // one arriving with a switch of workspace, is where it belongs at once.
    // Switching happens all day, and a dock sliding off as the windows come
    // in says nothing about where either went.
    readonly property real tuckTarget: window.tucked ? window.slotSize + window.gap : 0
    property real tuck: 0
    // The workspace the dock has been placed on. It follows a switch only
    // once everything the switch changes has settled, so whatever comes of
    // the switch finds the two apart, in whichever order the bindings update.
    property int tuckWorkspace: -1

    // Under a fullscreen window the dock is out of sight and stays where it
    // was on the workspace before. The compositor brings a layer it hid back
    // as last drawn, some frames before the shell can draw it again, and the
    // workspace gone back to is most often the one just left: tucked here, the
    // wallpaper would stand without its dock for those frames.
    function placeTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      if (window.present && tuckWorkspace === window.workspaceId) {
        tuckMotion.to = tuckTarget
        tuckMotion.start()
      } else {
        tuck = tuckTarget
      }
    }

    function catchUpTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      tuck = tuckTarget
    }

    function settleWorkspace() {
      tuckWorkspace = window.workspaceId
    }

    onTuckTargetChanged: placeTuck()
    Component.onCompleted: {
      settleWorkspace()
      tuck = tuckTarget
    }

    Connections {
      target: window
      function onWorkspaceIdChanged() { Qt.callLater(body.settleWorkspace) }
      function onShownChanged() { body.catchUpTuck() }
    }

    // Tucking away is quicker than coming back, though not so quick that the
    // dock seems to vanish rather than slide off. A gentler curve than
    // DockStyle.easeOut, which crosses the short slide in a frame or two.
    NumberAnimation {
      id: tuckMotion
      target: body
      property: "tuck"
      duration: DockStyle.duration(tuckMotion.to > 0 ? 156 : 180)
      easing.type: Easing.OutCubic
    }

    x: window.position === "left" ? -tuck
      : window.position === "right" ? window.width - width + tuck
      : Math.round((window.width - width) / 2)
    y: window.position === "top" ? -tuck
      : window.position === "bottom" ? window.height - height + tuck
      : Math.round((window.height - height) / 2)

    HoverHandler {
      id: bodyHover
      margin: reach.more
      onHoveredChanged: {
        if (hovered) body.follow(point.position)
        else if (window.autohide) hideTimer.restart()
      }
      // Only a real move clears it: the release itself reports the pointer too.
      onPointChanged: {
        if (hovered) body.follow(point.position)
        if (!window.hoverStale || window.dragging) return
        var at = point.position
        if (Math.hypot(at.x - window.dropPoint.x, at.y - window.dropPoint.y) > DockStyle.space(4)) window.hoverStale = false
      }
    }

    // The slot under the pointer, or -1.
    readonly property int pointed: bodyHover.hovered ? Math.floor(pointerAlong / window.slotSize) : -1

    // Icons swell around the pointer, and settle once it leaves.
    property real pointerAlong: 0
    property real swell: bodyHover.hovered && !window.dragging && !window.movingDock && !window.hoverStale && !window.menuOpen && !window.resizing ? 1 : 0
    Behavior on swell { NumberAnimation { duration: DockStyle.duration(140); easing.type: Easing.OutCubic } }

    // Not while the dock itself moves under a pointer that has not.
    function follow(at) {
      if (nudgeMotion.running) return
      pointerAlong = window.vertical ? at.y : at.x
    }

    readonly property var wave: swell > 0 && window.magnification > 0
      ? DockModel.swell(pointerAlong / window.slotSize, window.slotCount, window.magnification * swell, window.iconSize) : null

    // Of the icon in a slot, counting the apps button as the first.
    function scaleAt(slot) {
      if (window.magnification === 0) return pointed === slot && swell > 0 ? 1 + 0.12 * swell : 1
      return wave && slot < wave.scale.length ? wave.scale[slot] : 1
    }

    function shiftAt(slot) {
      return wave && slot < wave.shift.length ? wave.shift[slot] : 0
    }

    // One line sets off the apps button, one the apps that are only running, and
    // one what waits at the end. Dragging a line across the dock resizes it.
    component Divider: Item {
      id: divider
      property int slot: 0
      property bool wanted: true
      readonly property real shift: body.wave && slot < body.wave.edge.length ? body.wave.edge[slot] : 0
      visible: wanted && !window.dragging && window.insertIndex < 0
      z: 1
      width: window.vertical ? window.slotSize : DockStyle.space(8)
      height: window.vertical ? DockStyle.space(8) : window.slotSize
      x: window.vertical ? window.leftInset : slot * window.slotSize + shift - width / 2
      y: window.vertical ? slot * window.slotSize + shift - height / 2 : window.topInset

      Rectangle {
        anchors.centerIn: parent
        color: DockStyle.alpha(DockColors.foreground, resizeMouse.containsMouse || resizeMouse.pressed ? 0.6 : 0.22)
        width: window.vertical ? Math.round(window.iconSize * 0.8) : 1
        height: window.vertical ? 1 : Math.round(window.iconSize * 0.8)
      }

      MouseArea {
        id: resizeMouse
        property real from: 0
        property int sizeFrom: 0
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: window.vertical ? Qt.SizeHorCursor : Qt.SizeVerCursor
        // Measured against the window, as the line moves with the size.
        function inward(event) {
          var at = mapToItem(window.contentItem, event.x, event.y)
          return window.position === "left" ? at.x : window.position === "right" ? window.width - at.x
            : window.position === "top" ? at.y : window.height - at.y
        }
        onPressed: function(event) {
          if (event.button !== Qt.LeftButton || !window.dock) return
          window.closeMenu()
          window.closeHint()
          from = inward(event)
          sizeFrom = window.iconSize
        }
        onPositionChanged: function(event) {
          if (!(pressedButtons & Qt.LeftButton)) return
          // A click that slips is no wish for another size.
          if (!window.resizing) {
            if (Math.abs(inward(event) - from) < DockStyle.space(6)) return
            from = inward(event)
            window.resizing = true
          }
          window.dock.iconSize = Math.max(24, Math.min(80, Math.round(sizeFrom + inward(event) - from)))
        }
        onReleased: {
          if (!window.resizing) return
          window.resizing = false
          window.dock.saveState()
          if (window.autohide) hideTimer.restart()
        }
        onCanceled: window.resizing = false
        onClicked: function(event) {
          if (event.button === Qt.RightButton) window.openSettingsMenu(appsButton)
        }
      }
    }
    Divider { slot: 1; wanted: appRepeater.count > 0 }
    Divider {
      readonly property int start: window.dock ? DockModel.looseStart(window.dock.items) : -1
      slot: start + 1
      wanted: start > 0
    }
    Divider {
      slot: appRepeater.count + 1
      wanted: window.slotCount > slot
    }

    // An app that joins or leaves moves the rest along instead of making them
    // jump: the dock starts from where it was and closes up.
    property real nudge: 0
    property int slotsBefore: -1
    readonly property int slotsNow: window.slotCount
    onSlotsNowChanged: {
      if (slotsBefore >= 0 && window.contentShown && !window.dragging && window.insertIndex < 0) {
        nudgeMotion.stop()
        nudge += (slotsNow - slotsBefore) * window.slotSize / 2
        nudgeMotion.start()
      }
      slotsBefore = slotsNow
    }
    NumberAnimation { id: nudgeMotion; target: body; property: "nudge"; to: 0; duration: DockStyle.duration(200); easing.type: Easing.OutCubic
      onFinished: if (bodyHover.hovered) body.follow(bodyHover.point.position) }
    transform: Translate { x: window.vertical ? 0 : body.nudge; y: window.vertical ? body.nudge : 0 }

    Grid {
      id: slots
      // Not after a drag, whose icons are already where they belong.
      move: Transition {
        enabled: window.animateShifts && !window.dragging && nudgeMotion.running
        NumberAnimation { properties: "x,y"; duration: DockStyle.duration(200); easing.type: Easing.OutCubic }
      }
      anchors.centerIn: parent
      // Always one row. Following the count would wrap the last icon onto a
      // second one for as long as the count is ahead of the icons.
      columns: window.vertical ? 1 : 200

      AppsSlot { id: appsButton }

      Repeater {
        id: appRepeater
        model: window.dock ? window.dock.itemModel : null

        delegate: AppSlot {}
      }

      Repeater {
        id: minimizedRepeater
        // Kept by window, so a thumbnail survives other windows coming and going.
        model: ScriptModel {
          objectProp: "address"
          values: window.dock ? window.dock.minimizedWindows : []
        }

        delegate: MinimizedSlot {}
      }

      PlaceSlot {
        place: "downloads"
        slotIndex: 1 + appRepeater.count + minimizedRepeater.count
      }

      PlaceSlot {
        place: "trash"
        slotIndex: 2 + appRepeater.count + minimizedRepeater.count
      }
    }
  }

  // Where icons have grown past the strip: a click or a turn of the wheel there
  // is for the icon it lands on.
  MouseArea {
    id: overhang
    visible: reach.more > 0
    x: window.position === "left" ? body.x + body.width : reach.x
    y: window.position === "top" ? body.y + body.height : reach.y
    width: window.vertical ? reach.more : body.width
    height: window.vertical ? body.height : reach.more
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    cursorShape: Qt.PointingHandCursor
    readonly property var under: {
      for (var i = 0; i < slots.children.length; i++)
        if (slots.children[i].visible && slots.children[i].slotIndex === body.pointed && slots.children[i].mouse) return slots.children[i].mouse
      return null
    }
    onClicked: function(event) { if (under) under.clicked(event) }
    onWheel: function(event) { if (under) under.wheel(event) }
  }

  component Slot: Item {
    id: slot

    // Only the dragged icon is lifted while a drag is on; none of the others
    // pop as it passes over them.
    property int slotIndex: 0
    // How far a swelling dock has pushed what is drawn here along.
    readonly property real spread: body.shiftAt(slotIndex)
    readonly property real spreadX: window.vertical ? 0 : spread
    readonly property real spreadY: window.vertical ? spread : 0
    // Told from where the pointer is along the dock: Qt drops an item's hover
    // partway up a grown icon, which is outside the slot's own bounds.
    readonly property bool hovered: visible && body.pointed === slotIndex && !window.hoverStale && !window.dragging && !window.resizing
    property bool pressed: mouse.pressed
    property alias mouse: mouse

    // An app that joins fades in as the others make room. Not as the grid's own
    // transition: the next app to join would cut it short, and at login, when
    // they all come at once, that left their icons see-through.
    Component.onCompleted: Qt.callLater(function() { if (slot && nudgeMotion.running) arrival.start() })
    NumberAnimation { id: arrival; target: slot; property: "opacity"; from: 0; to: 1; duration: DockStyle.duration(200) }

    width: window.slotSize + (window.vertical ? window.gap : 0)
    height: window.slotSize + (window.vertical ? 0 : window.gap)

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    }
  }

  component AppsSlot: Slot {
    id: appsSlot

    property real displayedShift: window.insertIndex >= 0 ? -window.slotSize / 2 : 0
    property point pressPoint
    property bool dragged: false

    mouse.cursorShape: window.movingDock ? Qt.ClosedHandCursor : Qt.PointingHandCursor

    // Where the pointer is on the screen, which the dock's edge is chosen by.
    function screenPoint(event) {
      var at = window.origin()
      var point = appsSlot.mapToItem(window.contentItem, event.x, event.y)
      return Qt.point(at.x + point.x, at.y + point.y)
    }

    // Only the left button drags; another pressed meanwhile is no part of it.
    // A drag dropped away from the button is followed by no click to clear
    // its mark, so any press outside a drag starts clean.
    mouse.onPressed: function(event) {
      if (!window.movingDock) appsSlot.dragged = false
      if (event.button === Qt.LeftButton) appsSlot.pressPoint = Qt.point(event.x, event.y)
    }

    // Past a short way from where it was pressed, the press is a move of the
    // whole dock rather than a click. From then on the dock dims and an
    // outline shows the edge it would land on.
    mouse.onPositionChanged: function(event) {
      if (!(appsSlot.mouse.pressedButtons & Qt.LeftButton)) return
      if (!window.movingDock) {
        if (Math.hypot(event.x - appsSlot.pressPoint.x, event.y - appsSlot.pressPoint.y) < DockStyle.space(6)) return
        window.closeMenu()
        window.closeHint()
        appsSlot.dragged = true
        window.movingDock = true
      }
      window.trackMove(appsSlot.screenPoint(event))
    }

    mouse.onReleased: function(event) {
      if (!window.movingDock || event.button !== Qt.LeftButton) return
      window.trackMove(appsSlot.screenPoint(event))
      var edge = window.dock ? window.dock.moveEdge : ""
      window.endMove()
      if (edge && edge !== window.position) window.moveTo(edge)
      else if (window.autohide) hideTimer.restart()
    }

    mouse.onCanceled: {
      window.endMove()
      if (window.autohide) hideTimer.restart()
    }

    Behavior on displayedShift {
      enabled: window.animateShifts
      NumberAnimation { duration: DockStyle.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: DockStyle.easeOut }
    }


    mouse.onClicked: function(event) {
      // A drag ends in a release over the button, which is not a click on it.
      if (appsSlot.dragged) {
        appsSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openSettingsMenu(appsSlot)
        return
      }
      window.closeMenu()
      window.closeHint()
      if (window.dock) window.dock.openApps()
    }

    onHoveredChanged: hovered ? window.wantHint(window.appsKey, appsSlot) : window.leaveHint(window.appsKey)

    // A grid of app squares reads as "all apps" in any icon theme. Drawn
    // rather than taken from a font, so its edges stay crisp on the
    // transparent dock and it fills its slot like the app icons beside it.
    Item {
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      scale: body.scaleAt(0)
      transformOrigin: window.popOrigin
      transform: Translate {
        x: (window.vertical ? 0 : appsSlot.displayedShift) + appsSlot.spreadX
        y: (window.vertical ? appsSlot.displayedShift : 0) + appsSlot.spreadY
      }

      Grid {
        // Snapped to device pixels, so a scaled display can use its half steps.
        readonly property real square: Math.round(window.iconSize * 0.185 * Screen.devicePixelRatio) / Screen.devicePixelRatio
        // A theme change fades it with the bar's palette.
        property color tint: DockColors.bar.text

        Behavior on tint { ColorAnimation { duration: DockStyle.duration(250); easing.type: Easing.OutCubic } }

        anchors.centerIn: parent
        columns: 3
        spacing: Math.round(window.iconSize * 0.09)

        Repeater {
          model: 9

          delegate: Rectangle {
            width: parent.square
            height: parent.square
            radius: Math.max(1, Math.round(parent.square * 0.2))
            color: parent.tint
          }
        }
      }
    }
  }

  component AppSlot: Slot {
    id: appSlot

    required property int index
    required property string key
    slotIndex: index + 1
    readonly property var modelData: window.dock ? window.dock.itemFor(key) : null
    readonly property bool launching: !!window.dock && window.dock.isLaunching(key)
    readonly property bool lifted: window.dragIndex === index
    property point pressPoint
    property bool dragged: false
    // 0 at rest, 1 at the top of a launching app's bounce.
    property real hop: 0
    readonly property var windows: modelData ? modelData.windows : []
    readonly property bool focused: windows.some(function(window) { return window.toplevel && window.toplevel.activated })
    readonly property bool parked: windows.length > 0 && windows.every(function(window) { return window.minimized })
    readonly property int unread: window.dock && window.dock.unread[key] ? window.dock.unread[key] : 0
    // How far the icon stands off the edge: bouncing, or pulled off the dock.
    readonly property real lift: hop * DockStyle.space(16) + (lifted ? window.dragLift : 0)
    readonly property real liftX: window.position === "left" ? lift : window.position === "right" ? -lift : 0
    readonly property real liftY: window.position === "top" ? lift : window.position === "bottom" ? -lift : 0

    onHoveredChanged: hovered ? window.wantHint(key, appSlot) : window.leaveHint(key)

    // A notch of the wheel, or as much on a touchpad, goes to the next window.
    property real wheelTravel: 0
    mouse.onWheel: function(event) {
      wheelTravel += event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
      if (Math.abs(wheelTravel) < 120) return
      var step = wheelTravel > 0 ? -1 : 1
      wheelTravel = 0
      if (window.dock) window.dock.cycle(appSlot.modelData, step)
    }

    // Slots between where the dragged app was and where it would land step
    // aside to make room; the dragged one follows the pointer.
    readonly property real shift: window.insertIndex >= 0 ? (index >= window.insertIndex ? 1 : -1) * window.slotSize / 2
      : !window.dragging ? 0
      : lifted ? window.dragOffset
      : (window.dragIndex < index && index <= window.dropIndex) ? -window.slotSize
      : (window.dropIndex <= index && index < window.dragIndex) ? window.slotSize
      : 0
    property real displayedShift: shift

    // Only while dragging: once the drop reorders the slots, they are already
    // where they were shown.
    Behavior on displayedShift {
      enabled: window.animateShifts && ((window.dragging && !appSlot.lifted) || window.insertIndex >= 0)
      NumberAnimation { duration: DockStyle.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: DockStyle.easeOut }
    }

    z: lifted ? 1 : 0

    // The slot, and the pointer handling in it, stays where it is; only the
    // icon moves. Reading the pointer through a slot that moves with it would
    // feed each move back into the next.
    function bodyPoint(event) {
      return appSlot.mapToItem(body, event.x, event.y)
    }

    mouse.onPressed: function(event) {
      appSlot.dragged = false
      if (event.button === Qt.LeftButton) appSlot.pressPoint = appSlot.bodyPoint(event)
    }

    mouse.onPositionChanged: function(event) {
      if (!(appSlot.mouse.pressedButtons & Qt.LeftButton)) return
      var point = appSlot.bodyPoint(event)
      var delta = window.vertical ? point.y - appSlot.pressPoint.y : point.x - appSlot.pressPoint.x
      var away = window.position === "left" ? point.x - appSlot.pressPoint.x
        : window.position === "right" ? appSlot.pressPoint.x - point.x
        : window.position === "top" ? point.y - appSlot.pressPoint.y
        : appSlot.pressPoint.y - point.y
      // A press that wanders is a drag in the making, not a click.
      if (Math.hypot(point.x - appSlot.pressPoint.x, point.y - appSlot.pressPoint.y) > DockStyle.space(4)) appSlot.dragged = true
      if (!window.dragging) {
        if (Math.abs(delta) < DockStyle.space(6) && away < DockStyle.space(12)) return
        window.closeMenu()
        window.closeHint()
        // The landing slot first: with the dragged slot set and no landing
        // slot yet, every slot before it would count as in between and step
        // aside for a moment.
        window.dropIndex = appSlot.index
        window.dragIndex = appSlot.index
      }
      if (!appSlot.lifted) return
      window.dragOffset = delta
      window.dragLift = Math.max(0, away)
      window.dropIndex = window.unpinning ? appSlot.index : DockModel.dropIndex(appSlot.index, delta, window.slotSize, appRepeater.count)
    }

    mouse.onReleased: function(event) {
      if (!appSlot.lifted) return
      window.dropPoint = appSlot.mapToItem(body, event.x, event.y)
      var from = window.dragIndex
      var to = window.dropIndex
      var unpin = window.unpinning
      var key = appSlot.key
      appSlot.dragged = true
      window.endDrag()
      if (unpin) window.dock.setPinned(key, false)
      else window.dock.moveItem(from, to)
    }

    mouse.onCanceled: if (appSlot.lifted) window.endDrag()

    mouse.onClicked: function(event) {
      // A drag ends in a release over the app, which is not a click on it.
      if (appSlot.dragged) {
        appSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openMenu(appSlot.modelData, appSlot)
        return
      }
      window.closeMenu()
      window.closeHint()
      if (event.button === Qt.MiddleButton) window.dock.launch(appSlot.modelData)
      else window.dock.activate(appSlot.modelData)
    }

    Item {
      id: iconBox
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      opacity: appSlot.lifted && window.unpinning ? 0.45 : appSlot.parked ? 0.6 : 1
      transform: Translate {
        x: (window.vertical ? 0 : appSlot.displayedShift) + appSlot.liftX + appSlot.spreadX
        y: (window.vertical ? appSlot.displayedShift : 0) + appSlot.liftY + appSlot.spreadY
      }
      scale: appSlot.lifted ? 1.15 : body.scaleAt(appSlot.slotIndex) * (window.dropKey === appSlot.key ? 1.12 : 1)
      transformOrigin: window.popOrigin

      Behavior on opacity { NumberAnimation { duration: DockStyle.duration(120) } }

      AppIcon {
        anchors.fill: parent
        source: window.dock && appSlot.modelData ? window.dock.iconFor(appSlot.modelData) : ""
      }

      // Unread notifications.
      Rectangle {
        visible: appSlot.unread > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: -DockStyle.space(4)
        width: Math.max(height, badge.implicitWidth + DockStyle.space(8))
        height: DockStyle.space(16)
        radius: height / 2
        color: DockColors.urgent

        Text {
          id: badge
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: appSlot.unread > 99 ? "99+" : appSlot.unread
          color: DockColors.background
          font.family: DockStyle.font.family
          font.pixelSize: DockStyle.font.caption
          font.bold: true
        }
      }
    }

    // A dot for each window, up to three; the first stretches while the app has
    // the focus. They sit between the icon and the screen edge.
    Grid {
      id: marks
      readonly property int thickness: DockStyle.space(4)
      readonly property real inset: (window.iconInset - thickness) / 2
      readonly property bool atStart: window.position === "left" || window.position === "top"
      readonly property real across: atStart ? inset : window.slotSize - inset - thickness

      visible: appSlot.windows.length > 0 && !appSlot.lifted
      columns: window.vertical ? 1 : 3
      spacing: DockStyle.space(3)
      x: window.vertical ? window.leftInset + across : Math.round((window.slotSize - width) / 2) + appSlot.displayedShift + appSlot.spreadX
      y: window.vertical ? Math.round((window.slotSize - height) / 2) + appSlot.displayedShift + appSlot.spreadY : window.topInset + across

      Repeater {
        model: Math.min(3, appSlot.windows.length)

        delegate: Rectangle {
          required property int index
          property real length: appSlot.focused && index === 0 ? DockStyle.space(14) : marks.thickness

          width: window.vertical ? marks.thickness : length
          height: window.vertical ? length : marks.thickness
          radius: marks.thickness / 2
          color: appSlot.focused ? DockColors.accent : DockStyle.alpha(DockColors.foreground, appSlot.parked ? 0.35 : 0.7)

          Behavior on length { NumberAnimation { duration: DockStyle.duration(160); easing.type: Easing.OutCubic } }
          Behavior on color { ColorAnimation { duration: DockStyle.duration(160) } }
        }
      }
    }

    // Files dropped on the app open in it, if it takes any.
    DropArea {
      anchors.fill: parent
      onEntered: function(drag) {
        if (drag.hasUrls && window.dock.canOpen(appSlot.modelData)) window.dropKey = appSlot.key
        else drag.accepted = false
      }
      onExited: if (window.dropKey === appSlot.key) window.dropKey = ""
      onDropped: function(drop) {
        window.dropKey = ""
        window.dock.openWith(appSlot.modelData, window.dock.filesIn(drop))
        drop.accept(Qt.CopyAction)
      }
    }

    // An app that is starting bounces until its window is there.
    SequentialAnimation {
      running: appSlot.launching && !DockStyle.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) settle.restart()

      NumberAnimation { target: appSlot; property: "hop"; to: 1; duration: 260; easing.type: Easing.OutQuad }
      NumberAnimation { target: appSlot; property: "hop"; to: 0; duration: 260; easing.type: Easing.InQuad }
      PauseAnimation { duration: 90 }
    }
    NumberAnimation { id: settle; target: appSlot; property: "hop"; to: 0; duration: 140; easing.type: Easing.InQuad }
  }

  // A window minimized to the dock: a picture of it, with its app's icon in the
  // corner. A click brings it back.
  component MinimizedSlot: Slot {
    id: parkedSlot

    required property var modelData
    required property int index
    readonly property var item: window.dock ? window.dock.itemFor(modelData.app) : null
    slotIndex: 1 + appRepeater.count + index

    onHoveredChanged: hovered ? window.wantHint("\u0000window:" + modelData.address, parkedSlot)
      : window.leaveHint("\u0000window:" + modelData.address)
    readonly property string hintText: modelData.toplevel && modelData.toplevel.title ? modelData.toplevel.title : "Minimized window"

    mouse.onClicked: function(event) {
      window.closeMenu()
      if (event.button === Qt.RightButton) {
        window.openMenu(parkedSlot.item, parkedSlot)
        return
      }
      window.closeHint()
      window.dock.bringForward(modelData)
    }

    Item {
      id: frame
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      scale: body.scaleAt(parkedSlot.slotIndex)
      transformOrigin: window.popOrigin
      transform: Translate { x: parkedSlot.spreadX; y: parkedSlot.spreadY }
      // Its place is empty until it gets there, and as soon as it leaves.
      opacity: window.dock && window.dock.isFlying(parkedSlot.modelData) ? 0 : 1
      Behavior on opacity { NumberAnimation { duration: DockStyle.duration(100) } }

      ScreencopyView {
        id: shot
        readonly property real fit: sourceSize.width > 0 && sourceSize.height > 0
          ? Math.min(parent.width / sourceSize.width, parent.height / sourceSize.height) : 0
        anchors.centerIn: parent
        width: Math.round(sourceSize.width * fit)
        height: Math.round(sourceSize.height * fit)
        captureSource: parkedSlot.modelData.toplevel
        live: false
      }

      Rectangle {
        visible: shot.hasContent
        anchors.fill: shot
        color: "transparent"
        border.width: 1
        border.color: DockStyle.alpha(DockColors.foreground, 0.3)
      }

      Image {
        readonly property real part: shot.hasContent ? 0.45 : 1
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: Math.round(parent.width * part)
        height: width
        sourceSize: Qt.size(96, 96)
        source: window.dock && parkedSlot.item ? window.dock.iconFor(parkedSlot.item) : ""
        smooth: true
        mipmap: true
      }
    }
  }

  // Downloads, which opens as a stack, or the Trash.
  component PlaceSlot: Slot {
    id: placeSlot

    property string place: ""
    readonly property bool isTrash: place === "trash"
    readonly property string hintText: isTrash ? "Trash" : "Downloads"
    readonly property string hintKey: "\u0000" + place
    visible: !!window.dock && window.dock.places

    onHoveredChanged: hovered ? window.wantHint(hintKey, placeSlot) : window.leaveHint(hintKey)

    mouse.onClicked: function(event) {
      var again = window.stackOpen
      window.closeMenu()
      window.closeHint()
      if (event.button === Qt.RightButton) window.openPlaceMenu(placeSlot.place, placeSlot)
      else if (placeSlot.isTrash) window.dock.openTrash()
      else if (!again) window.openStack(placeSlot)
    }

    Image {
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      sourceSize: Qt.size(160, 160)
      source: !window.dock || !window.dock.appLibrary ? ""
        : window.dock.appLibrary.iconSource(!placeSlot.isTrash ? "folder-download" : window.dock.trashCount > 0 ? "user-trash-full" : "user-trash")
      smooth: true
      mipmap: true
      scale: body.scaleAt(placeSlot.slotIndex) * (window.dropKey === placeSlot.place ? 1.12 : 1)
      transformOrigin: window.popOrigin
      transform: Translate { x: placeSlot.spreadX; y: placeSlot.spreadY }
    }

    DropArea {
      anchors.fill: parent
      enabled: placeSlot.isTrash
      onEntered: function(drag) {
        if (drag.hasUrls) window.dropKey = "trash"
        else drag.accepted = false
      }
      onExited: if (window.dropKey === "trash") window.dropKey = ""
      onDropped: function(drop) {
        window.dropKey = ""
        window.dock.trashFiles(window.dock.filesIn(drop))
        drop.accept(Qt.CopyAction)
      }
    }
  }

  // A theme switch redraws the theme's app icons. The icon on screen stays until
  // its successor has loaded, rather than blanking while it loads, and the new
  // one fades in over it like the bar's palette.
  component AppIcon: Item {
    id: appIcon

    property url source

    function reveal() {
      if (current.status !== Image.Loading && previous.source.toString() !== "") fadeIn.restart()
    }

    onSourceChanged: {
      fadeIn.stop()
      // Set while the current image still holds it, so it comes from the
      // cache. One still loading leaves the icon on screen where it is.
      if (current.status === Image.Ready) previous.source = current.source
      current.opacity = previous.source.toString() !== "" ? 0 : 1
      current.source = appIcon.source
      appIcon.reveal()
    }
    Component.onCompleted: current.source = appIcon.source

    Image {
      id: previous
      anchors.fill: parent
      sourceSize: current.sourceSize
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
    }

    Image {
      id: current
      anchors.fill: parent
      // Sharp at its largest too.
      sourceSize: Qt.size(160, 160)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
      onStatusChanged: appIcon.reveal()
    }

    NumberAnimation {
      id: fadeIn
      target: current
      property: "opacity"
      to: 1
      duration: DockStyle.duration(250)
      easing.type: Easing.OutCubic
      onFinished: previous.source = ""
    }
  }

  DockSurface {
    id: menu

    readonly property var item: window.menuItem
    readonly property bool hasEntry: !!item && !!window.dock && !!window.dock.entryFor(item)
    readonly property bool running: !!item && item.windows.length > 0
    readonly property var actions: item && window.dock ? window.dock.actionsFor(item) : []

    function widestRow() {
      var width = 0
      for (var i = 0; i < menuColumn.children.length; i++) {
        var row = menuColumn.children[i]
        if (row.visible && row.contentWidth > width) width = row.contentWidth
      }
      return Math.min(width, DockStyle.space(320))
    }

    visible: window.contentShown && (!!item || window.settingsMenu || window.placeMenu !== "")
    width: Math.max(DockStyle.space(140), Math.ceil(widestRow())) + padding * 2
    height: menuColumn.implicitHeight + padding * 2
    x: window.popupX(window.menuSlot, menu)
    y: window.popupY(window.menuSlot, menu)
    radius: DockStyle.surfaceRadius
    color: DockColors.popups.background
    border.color: DockColors.popups.border
    border.width: DockStyle.normalBorderWidth
    padding: DockStyle.spacing.sm

    Column {
      id: menuColumn
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset

      // The app's windows, by name.
      Repeater {
        model: menu.item ? menu.item.windows.slice(0, 5) : []

        delegate: DockMenuRow {
          required property var modelData

          text: modelData.toplevel && modelData.toplevel.title ? modelData.toplevel.title : "Untitled"
          checked: !!modelData.toplevel && modelData.toplevel.activated
          onTriggered: {
            window.dock.bringForward(modelData)
            window.closeMenu()
          }
        }
      }

      Rectangle {
        visible: menu.running
        width: parent.width
        height: 1
        color: DockStyle.alpha(DockColors.popups.text, 0.14)
      }

      DockMenuRow {
        visible: window.placeMenu !== ""
        text: "Open"
        onTriggered: {
          if (window.placeMenu === "trash") window.dock.openTrash()
          else window.dock.openPath(window.dock.downloadsPath)
          window.closeMenu()
        }
      }

      DockMenuRow {
        readonly property int count: window.dock ? window.dock.trashCount : 0
        visible: window.placeMenu === "trash" && count > 0
        text: !window.emptyArmed ? "Empty Trash…" : "Delete " + count + (count === 1 ? " item" : " items") + " for good"
        danger: window.emptyArmed
        onTriggered: {
          if (!window.emptyArmed) {
            window.emptyArmed = true
            return
          }
          window.dock.emptyTrash()
          window.closeMenu()
        }
      }

      DockMenuRow {
        visible: window.placeMenu !== ""
        text: "Hide Downloads and Trash"
        onTriggered: {
          window.dock.setPlaces(false)
          window.closeMenu()
        }
      }

      DockMenuRow {
        id: sizeRow
        visible: window.settingsMenu
        text: "Size"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "size"
        onHoveredChanged: if (hovered) window.openSubmenu = "size"
        onTriggered: window.openSubmenu = "size"
      }

      DockMenuRow {
        id: magnifyRow
        visible: window.settingsMenu
        text: "Magnification"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "magnify"
        onHoveredChanged: if (hovered) window.openSubmenu = "magnify"
        onTriggered: window.openSubmenu = "magnify"
      }

      DockMenuRow {
        id: effectRow
        visible: window.settingsMenu
        text: "Minimize effect"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "effect"
        onHoveredChanged: if (hovered) window.openSubmenu = "effect"
        onTriggered: window.openSubmenu = "effect"
      }

      DockMenuRow {
        id: positionRow
        visible: window.settingsMenu
        text: "Position"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "position"
        onHoveredChanged: if (hovered) window.openSubmenu = "position"
        onTriggered: window.openSubmenu = "position"
      }

      DockMenuRow {
        id: visibilityRow
        visible: window.settingsMenu
        text: "Visibility"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "visibility"
        onHoveredChanged: if (hovered) window.openSubmenu = "visibility"
        onTriggered: window.openSubmenu = "visibility"
      }

      DockMenuRow {
        id: backgroundRow
        visible: window.settingsMenu
        text: "Background"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "background"
        onHoveredChanged: if (hovered) window.openSubmenu = "background"
        onTriggered: window.openSubmenu = "background"
      }

      DockMenuRow {
        visible: window.settingsMenu
        text: "Downloads and Trash"
        checked: !!window.dock && window.dock.places
        onHoveredChanged: if (hovered) window.openSubmenu = ""
        onTriggered: {
          window.dock.setPlaces(!window.dock.places)
          window.closeMenu()
        }
      }

      DockMenuRow {
        visible: menu.hasEntry && menu.running
        text: "New Window"
        onTriggered: {
          window.dock.launch(menu.item)
          window.closeMenu()
        }
      }

      Repeater {
        model: menu.actions

        delegate: DockMenuRow {
          required property var modelData

          text: modelData.name
          onTriggered: {
            window.dock.launchAction(menu.item, modelData)
            window.closeMenu()
          }
        }
      }

      DockMenuRow {
        visible: menu.hasEntry
        text: menu.item && menu.item.pinned ? "Unpin from Dock" : "Pin to Dock"
        onTriggered: {
          window.dock.setPinned(menu.item.key, !menu.item.pinned)
          window.closeMenu()
        }
      }

      DockMenuRow {
        visible: menu.hasEntry
        text: "Open at Login"
        checked: !!menu.item && !!window.dock && window.dock.opensAtLogin(menu.item.key)
        onTriggered: {
          window.dock.toggleLogin(menu.item.key)
          window.closeMenu()
        }
      }

      DockMenuRow {
        visible: menu.running && menu.item.windows.some(function(window) { return !window.minimized })
        text: "Minimize"
        onTriggered: {
          window.dock.minimize(menu.item)
          window.closeMenu()
        }
      }

      DockMenuRow {
        visible: menu.running
        text: menu.running && menu.item.windows.length > 1 ? "Quit " + menu.item.windows.length + " Windows" : "Quit"
        onTriggered: {
          window.dock.quit(menu.item)
          window.closeMenu()
        }
      }
    }
  }

  // The newest downloads, as a stack that opens from the dock.
  DockSurface {
    id: stack

    readonly property int columns: 4
    readonly property int cell: DockStyle.space(92)
    readonly property int most: columns * (window.vertical ? 4 : 3)
    readonly property var files: window.dock ? window.dock.newest.slice(0, most) : []
    readonly property int shown: files.length
    readonly property int hidden: window.dock ? window.dock.downloadsCount - shown : 0

    visible: window.contentShown && window.stackOpen
    // Grows out of its icon.
    property real grown: visible ? 1 : 0
    Behavior on grown { NumberAnimation { duration: DockStyle.duration(180); easing.type: Easing.OutCubic } }
    opacity: grown
    scale: 0.85 + 0.15 * grown
    transformOrigin: window.popOrigin

    width: columns * cell + padding * 2
    height: stackColumn.implicitHeight + padding * 2
    x: window.popupX(window.menuSlot, stack)
    y: window.popupY(window.menuSlot, stack)
    radius: DockStyle.surfaceRadius
    color: DockColors.popups.background
    border.color: DockColors.popups.border
    border.width: DockStyle.normalBorderWidth
    padding: DockStyle.spacing.md

    Column {
      id: stackColumn
      x: stack.padding
      y: stack.padding
      width: parent.width - stack.padding * 2
      spacing: DockStyle.spacing.sm

      Text {
        visible: stack.shown === 0
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        topPadding: DockStyle.spacing.xl
        bottomPadding: DockStyle.spacing.xl
        text: "No downloads"
        color: DockColors.muted
        font.family: DockStyle.font.family
        font.pixelSize: DockStyle.font.body
      }

      Grid {
        columns: stack.columns

        Repeater {
          model: stack.visible ? stack.files : []

          delegate: Rectangle {
            id: file
            required property var modelData
            readonly property string name: modelData.name
            readonly property string path: modelData.path
            readonly property bool folder: modelData.folder
            readonly property string kind: DockModel.fileIcon(name, folder)

            width: stack.cell
            height: stack.cell
            radius: DockStyle.surfaceRadius - DockStyle.spacing.sm
            color: fileMouse.containsMouse ? DockStyle.hoverFill : "transparent"

            Image {
              id: fileImage
              // A picture shows itself; anything else, or one that will not load,
              // its kind.
              property bool plain: file.kind !== "image-x-generic"
              anchors.horizontalCenter: parent.horizontalCenter
              y: DockStyle.spacing.sm
              width: DockStyle.space(48)
              height: width
              asynchronous: true
              fillMode: Image.PreserveAspectFit
              sourceSize: Qt.size(128, 128)
              source: plain ? window.dock.appLibrary.iconSource([file.kind, "text-x-generic"]) : window.dock.fileUrl(file.path)
              onStatusChanged: if (status === Image.Error && !plain) plain = true
              smooth: true
              mipmap: true
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.top: fileImage.bottom
              anchors.topMargin: DockStyle.spacing.xs
              width: parent.width - DockStyle.spacing.sm * 2
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: file.name
              elide: Text.ElideMiddle
              color: DockColors.popups.text
              font.family: DockStyle.font.family
              font.pixelSize: DockStyle.font.caption
            }

            MouseArea {
              id: fileMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                window.dock.openPath(file.path)
                window.closeMenu()
              }
            }
          }
        }
      }

      DockMenuRow {
        text: stack.hidden > 0 ? "Open Downloads (" + stack.hidden + " more)" : "Open Downloads"
        onTriggered: {
          window.dock.openPath(window.dock.downloadsPath)
          window.closeMenu()
        }
      }
    }
  }

  // The preview and the gap around it, so a slow pointer can cross to it.
  Item {
    id: hintReach
    readonly property int margin: window.gap + DockStyle.space(4)
    x: hint.x - margin
    y: hint.y - margin
    width: hint.width + margin * 2
    height: hint.height + margin * 2
  }

  // The app's name, over a picture of each of its windows.
  DockSurface {
    id: hint

    // What is not an app says itself what it is called.
    readonly property string label: window.hintKey === window.appsKey ? "All apps"
      : window.hintSlot && window.hintSlot.hintText !== undefined ? window.hintSlot.hintText : ""
    readonly property bool isLabel: label !== ""
    // Clear of an icon at its largest. A bare name rides along with its icon;
    // previews hold still to be clicked.
    readonly property real off: Math.max(0, window.magnification - window.iconInset + window.gap)
    readonly property real ride: window.hintWindows.length === 0 && window.hintSlot ? window.hintSlot.spread : 0
    readonly property int cardWidth: DockStyle.space(192)
    readonly property int cardHeight: DockStyle.space(116)
    // As many as fit along the screen.
    readonly property int most: Math.max(1, Math.min(window.vertical ? 4 : 5, Math.floor(window.vertical
      ? (window.height - DockStyle.space(60)) / (cardHeight + DockStyle.space(34))
      : (window.width - DockStyle.space(40)) / (cardWidth + DockStyle.spacing.md))))
    readonly property int hidden: Math.max(0, window.hintWindows.length - most)

    visible: window.contentShown && (isLabel || !!window.hintItem) && !window.menuOpen && !window.dragging && !window.movingDock
    width: hintColumn.implicitWidth + padding * 2
    height: hintColumn.implicitHeight + padding * 2
    x: window.popupX(window.hintSlot, hint) + (window.position === "left" ? off : window.position === "right" ? -off : ride)
    y: window.popupY(window.hintSlot, hint) + (window.position === "top" ? off : window.position === "bottom" ? -off : ride)
    radius: window.hintWindows.length > 0 ? DockStyle.surfaceRadius : DockStyle.cornerRadius
    color: DockColors.popups.background
    border.color: DockColors.popups.border
    border.width: DockStyle.normalBorderWidth
    padding: window.hintWindows.length > 0 ? DockStyle.spacing.md : DockStyle.spacing.sm

    // Points at the icon it is about: a tip behind the edge, and a patch over the
    // stretch of border it comes out of.
    Rectangle {
      id: tip
      readonly property real middle: {
        if (!window.hintSlot || !hint.visible) return 0
        var at = window.hintSlot.mapToItem(window.contentItem, window.hintSlot.width / 2, window.hintSlot.height / 2)
        return (window.vertical ? at.y - hint.y : at.x - hint.x) + (window.hintSlot ? window.hintSlot.spread : 0)
      }
      z: -1
      width: DockStyle.space(11)
      height: width
      rotation: 45
      color: hint.color
      border.width: hint.border.width
      border.color: hint.border.color
      x: window.position === "left" ? -width / 2 : window.position === "right" ? hint.width - width / 2 : middle - width / 2
      y: window.position === "top" ? -height / 2 : window.position === "bottom" ? hint.height - height / 2 : middle - height / 2
    }

    Rectangle {
      readonly property real length: tip.width * 1.41 - 2
      color: hint.color
      width: window.vertical ? 3 : length
      height: window.vertical ? length : 3
      x: window.position === "left" ? -1 : window.position === "right" ? hint.width - 2 : tip.middle - length / 2
      y: window.position === "top" ? -1 : window.position === "bottom" ? hint.height - 2 : tip.middle - length / 2
    }

    HoverHandler {
      id: hintHover
      margin: hintReach.margin
      onHoveredChanged: hovered ? hintLeave.stop() : hintLeave.restart()
    }

    Column {
      id: hintColumn
      x: hint.padding
      y: hint.padding
      spacing: DockStyle.spacing.sm

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, DockStyle.space(260))
        elide: Text.ElideRight
        leftPadding: DockStyle.spacing.xs
        rightPadding: DockStyle.spacing.xs
        textFormat: Text.PlainText
        text: hint.isLabel ? hint.label
          : (window.dock ? window.dock.nameFor(window.hintItem) : "") + (hint.hidden > 0 ? "  +" + hint.hidden + " more" : "")
        color: DockColors.popups.text
        font.family: DockStyle.font.family
        font.pixelSize: DockStyle.font.body
        font.bold: window.hintWindows.length > 0
      }

      Grid {
        visible: window.hintWindows.length > 0
        columns: window.vertical ? 1 : Math.max(1, Math.min(hint.most, window.hintWindows.length))
        spacing: DockStyle.spacing.md

        Repeater {
          model: hint.visible ? window.hintWindows.slice(0, hint.most) : []

          delegate: Column {
            id: card

            required property var modelData
            readonly property var toplevel: modelData.toplevel
            readonly property bool active: !!toplevel && toplevel.activated

            spacing: DockStyle.spacing.xs

            Rectangle {
              width: hint.cardWidth
              height: hint.cardHeight
              radius: DockStyle.surfaceRadius - DockStyle.spacing.sm
              color: cardMouse.containsMouse || closeMouse.containsMouse ? DockStyle.selectedFill : DockStyle.hoverFill
              border.width: DockStyle.normalBorderWidth
              border.color: card.active ? DockColors.accent : DockStyle.alpha(DockColors.foreground, 0.12)

              // Stands in until the picture is there.
              Image {
                visible: !picture.hasContent
                anchors.centerIn: parent
                width: DockStyle.space(40)
                height: width
                sourceSize: Qt.size(80, 80)
                source: window.dock && window.hintItem ? window.dock.iconFor(window.hintItem) : ""
                opacity: 0.5
              }

              ScreencopyView {
                id: picture
                readonly property real room: DockStyle.spacing.xs
                readonly property real fit: sourceSize.width > 0 && sourceSize.height > 0
                  ? Math.min((parent.width - room * 2) / sourceSize.width, (parent.height - room * 2) / sourceSize.height) : 0
                anchors.centerIn: parent
                width: Math.round(sourceSize.width * fit)
                height: Math.round(sourceSize.height * fit)
                captureSource: card.toplevel
                // One picture as the preview opens, not a live one: Hyprland 0.57
                // crashes on logout while a window is still being captured.
                live: false
              }

              MouseArea {
                id: cardMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                onClicked: function(event) {
                  if (event.button === Qt.MiddleButton) {
                    card.toplevel.close()
                    return
                  }
                  window.dock.bringForward(card.modelData)
                  window.closeHint()
                }
              }

              Rectangle {
                visible: cardMouse.containsMouse || closeMouse.containsMouse
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: DockStyle.spacing.sm
                width: DockStyle.space(20)
                height: width
                radius: width / 2
                color: closeMouse.containsMouse ? DockColors.urgent : DockColors.background

                Text {
                  anchors.centerIn: parent
                  text: "×"
                  color: closeMouse.containsMouse ? DockColors.background : DockColors.foreground
                  font.family: DockStyle.font.family
                  font.pixelSize: DockStyle.font.heading
                }

                MouseArea {
                  id: closeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: card.toplevel.close()
                }
              }
            }

            Item {
              width: hint.cardWidth
              height: title.implicitHeight

              Text {
                id: title
                anchors.left: parent.left
                anchors.right: place.left
                anchors.rightMargin: DockStyle.spacing.sm
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: card.toplevel && card.toplevel.title ? card.toplevel.title : "Untitled"
                color: card.active ? DockColors.accent : DockColors.popups.text
                font.family: DockStyle.font.family
                font.pixelSize: DockStyle.font.caption
              }

              Text {
                id: place
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: card.modelData.minimized ? "minimized" : "workspace " + card.modelData.workspaceId
                color: DockColors.muted
                font.family: DockStyle.font.family
                font.pixelSize: DockStyle.font.caption
              }
            }
          }
        }
      }
    }
  }

  DockSurface {
    id: submenu

    // Wide enough for its longest choice with its tick, which a translation
    // can make longer than any in English: of the choices showing, or of every
    // submenu's.
    function widestOf(showing) {
      var width = 0
      for (var i = 0; i < submenuColumn.children.length; i++) {
        var choice = submenuColumn.children[i]
        if ((choice.visible || !showing) && choice.contentWidth > width) width = choice.contentWidth
      }
      return width
    }
    readonly property Item row: window.openSubmenu === "position" ? positionRow
      : window.openSubmenu === "visibility" ? visibilityRow
      : window.openSubmenu === "background" ? backgroundRow
      : window.openSubmenu === "size" ? sizeRow
      : window.openSubmenu === "magnify" ? magnifyRow
      : window.openSubmenu === "effect" ? effectRow
      : null

    visible: menu.visible && window.settingsMenu && !!row
    width: Math.max(DockStyle.space(140), Math.ceil(widestOf(true))) + padding * 2
    height: submenuColumn.implicitHeight + padding * 2
    x: window.submenuX(submenu)
    y: window.submenuY(row, submenu)
    radius: DockStyle.surfaceRadius
    color: DockColors.popups.background
    border.color: DockColors.popups.border
    border.width: DockStyle.normalBorderWidth
    padding: DockStyle.spacing.sm

    Column {
      id: submenuColumn
      x: submenu.contentLeftInset
      y: submenu.contentTopInset
      width: submenu.width - submenu.contentLeftInset - submenu.contentRightInset

      Repeater {
        model: [["top", "Top"], ["bottom", "Bottom"], ["left", "Left"], ["right", "Right"]]

        // Each row acts, then closes the menu: the actions read its item.
        delegate: DockMenuRow {
          required property var modelData

          // The bar's edge is no place for the dock, so it isn't offered.
          visible: window.openSubmenu === "position" && modelData[0] !== window.barEdge
          text: modelData[1]
          checked: window.position === modelData[0]
          onTriggered: {
            if (modelData[0] !== window.position) window.moveTo(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["always", "Always visible"], ["first-app", "Until a window opens"], ["hidden", "Only at the edge"]]

        delegate: DockMenuRow {
          required property var modelData

          visible: window.openSubmenu === "visibility"
          text: modelData[1]
          checked: !!window.dock && window.dock.visibility === modelData[0]
          onTriggered: {
            if (window.dock) window.dock.setDockVisibility(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [[32, "Small"], [44, "Medium"], [56, "Large"], [72, "Extra large"]]

        delegate: DockMenuRow {
          required property var modelData

          visible: window.openSubmenu === "size"
          text: modelData[1]
          checked: !!window.dock && window.dock.iconSize === modelData[0]
          onTriggered: {
            if (window.dock) window.dock.setIconSize(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["genie", "Genie"], ["scale", "Scale"], ["off", "None"]]

        delegate: DockMenuRow {
          required property var modelData

          visible: window.openSubmenu === "effect"
          text: modelData[1]
          checked: !!window.dock && window.dock.minimizeEffect === modelData[0]
          onTriggered: {
            if (window.dock) window.dock.setMinimizeEffect(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["off", "Off"], ["normal", "Normal"], ["large", "Large"]]

        delegate: DockMenuRow {
          required property var modelData

          visible: window.openSubmenu === "magnify"
          text: modelData[1]
          checked: !!window.dock && window.dock.magnification === modelData[0]
          onTriggered: {
            if (window.dock) window.dock.setMagnification(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["auto", "Auto"], ["glassy", "Glassy"], ["none", "Clear"]]

        delegate: DockMenuRow {
          required property var modelData

          visible: window.openSubmenu === "background"
          text: modelData[1]
          checked: !!window.dock && window.dock.background === modelData[0]
          onTriggered: {
            if (window.dock) window.dock.setDockBackground(modelData[0])
            window.closeMenu()
          }
        }
      }
    }
  }
}
