import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../.."
import "DockModel.js" as DockModel

// An app dock: pinned apps, running apps, and a grid of every app. A floating
// workspace has no tiles to hand the apps out, so the dock is a place to find
// them there. Tiled workspaces get it too, unless turned off. It stays out
// on an empty workspace and hides once there is a window, and it is where
// minimized windows wait. Settings and pinned apps persist in
// ~/.local/state/dotfiles/dock.json.
Item {
  id: root

  property var pluginHost: null
  property string pluginId: ""
  property var manifest: null

  DockAppLibrary { id: library }
  readonly property var appLibrary: library

  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
    || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/dock.json"
  readonly property var defaultPinned: []
  readonly property var defaultDockConfig: ({
    position: "bottom",
    visibility: "always",
    background: "auto",
    pinned: root.defaultPinned
  })

  property bool dockEnabled: true
  property string configuredPosition: "bottom"
  property string configuredVisibility: "always"
  property string configuredBackground: "auto"
  property int iconSize: 44
  property string magnification: "normal"
  // The Downloads stack and the Trash at the end of the dock.
  property bool places: true
  property var pinned: []
  property bool stateLoaded: false

  readonly property var dockConfig: ({
    position: root.configuredPosition,
    visibility: root.configuredVisibility,
    background: root.configuredBackground,
    pinned: root.pinned
  })
  readonly property string position: DockModel.normalizePosition(dockConfig.position)
  readonly property bool vertical: DockModel.isVertical(position)
  readonly property string visibility: !root.dockEnabled ? "off" : DockModel.normalizeVisibility(dockConfig.visibility, false)
  // Auto unless set to glassy or none, or turned on or off as the
  // backdrop it used to be.
  readonly property string background: dockConfig.background || (dockConfig.backdrop === false ? "none" : dockConfig.backdrop === true ? "glassy" : "auto")
  readonly property bool blurred: background !== "none" && visibility !== "off"

  // A dock being dragged by its apps button: the screen it is on, the edge it
  // would land on, and its size, for the outline that previews the move.
  property var moveScreen: null
  property string moveEdge: ""
  property real moveLength: 0
  property real moveThickness: 0

  // The dock's order for the session, as desktop ids, set when the user moves
  // an app: a drag moves it, and keeping it in the dock puts it at the end. An
  // app the order does not know yet goes at the end. Pins are saved in this
  // order.
  property var order: []

  // A reorder shows at once rather than when the saved config comes back.
  // Pins saved from outside the dock in another order, such as a reset to the
  // defaults, take over from the session's order.
  property var pendingPins: null
  onDockConfigChanged: {
    if (!pendingPins && !DockModel.orderKeepsPins(order, DockModel.pinnedIds(dockConfig, defaultDockConfig))) order = []
    pendingPins = null
  }

  function normalizePinnedList(list) {
    var out = []
    if (!Array.isArray(list)) return out
    for (var i = 0; i < list.length; i++) {
      var id = DockModel.normalizeId(list[i])
      if (id && out.indexOf(id) === -1) out.push(id)
    }
    return out
  }

  function loadState(raw) {
    var enabled = true
    var position = "bottom"
    var visibility = "always"
    var background = "auto"
    var pins = root.normalizePinnedList(root.defaultPinned)
    var visibilityOff = false
    try {
      var data = JSON.parse(String(raw || ""))
      if (data && typeof data === "object") {
        enabled = data.enabled !== false
        position = DockModel.normalizePosition(data.position)
        if (data.visibility === undefined || data.visibility === null) {
          visibility = data.autohide === true ? "hidden" : "always"
        } else {
          var v = String(data.visibility).trim().toLowerCase()
          if (v === "off") {
            visibilityOff = true
            visibility = "always"
          } else if (["always", "first-app", "hidden"].indexOf(v) >= 0) {
            visibility = v
          }
        }
        var b = data.background === undefined || data.background === null
          ? "" : String(data.background).trim().toLowerCase()
        if (b !== "auto" && b !== "glassy" && b !== "none") {
          if (data.backdrop === false) b = "none"
          else if (data.backdrop === true) b = "glassy"
          else b = "auto"
        }
        background = b
        root.iconSize = Math.max(24, Math.min(80, Math.round(Number(data.iconSize) || 44)))
        root.magnification = ["off", "normal", "large"].indexOf(data.magnification) >= 0 ? data.magnification : "normal"
        root.places = data.places !== false
        root.minimizeEffect = ["genie", "scale", "off"].indexOf(data.minimizeEffect) >= 0 ? data.minimizeEffect : "genie"
        root.loginApps = root.normalizePinnedList(data.openAtLogin)
        if (Array.isArray(data.pinned)) pins = root.normalizePinnedList(data.pinned)
      }
    } catch (e) {
      // Keep defaults on malformed or missing state.
    }
    if (!root.stateLoaded) loginJob.running = true
    root.stateLoaded = true
    root.configuredPosition = position
    root.configuredVisibility = visibility
    root.configuredBackground = background
    root.pinned = pins
    root.dockEnabled = enabled && !visibilityOff
  }

  function saveState() {
    var dir = root.statePath.replace(/\/[^/]*$/, "")
    Quickshell.execDetached(["mkdir", "-p", dir])
    dockFile.setText(JSON.stringify({
      version: 1,
      enabled: root.dockEnabled,
      position: root.configuredPosition,
      visibility: root.configuredVisibility,
      background: root.configuredBackground,
      iconSize: root.iconSize,
      magnification: root.magnification,
      places: root.places,
      minimizeEffect: root.minimizeEffect,
      openAtLogin: root.loginApps,
      pinned: root.pinned
    }, null, 2) + "\n")
  }

  function setDockPosition(value) {
    var edge = String(value || "").trim().toLowerCase()
    if (["top", "bottom", "left", "right"].indexOf(edge) === -1) return "invalid"
    root.configuredPosition = edge
    root.saveState()
    return edge
  }

  function setDockVisibility(value) {
    var mode = String(value || "").trim().toLowerCase()
    if (["always", "first-app", "hidden", "off"].indexOf(mode) === -1) return "invalid"
    if (mode === "off") {
      root.dockEnabled = false
    } else {
      root.configuredVisibility = mode
      root.dockEnabled = true
    }
    root.saveState()
    if (mode === "off") root.restoreMinimizedWindows()
    return mode
  }

  function setDockBackground(value) {
    var mode = String(value || "").trim().toLowerCase()
    if (["auto", "glassy", "none"].indexOf(mode) === -1) return "invalid"
    root.configuredBackground = mode
    root.saveState()
    return mode
  }

  function setIconSize(value) {
    root.iconSize = Math.max(24, Math.min(80, Math.round(Number(value) || 44)))
    root.saveState()
    return String(root.iconSize)
  }

  function setMagnification(value) {
    if (["off", "normal", "large"].indexOf(value) < 0) return "invalid"
    root.magnification = value
    root.saveState()
    return value
  }

  // Apps that open with the session.
  property var loginApps: []

  function opensAtLogin(key) {
    return root.loginApps.indexOf(DockModel.normalizeId(key)) >= 0
  }

  function toggleLogin(key) {
    var id = DockModel.normalizeId(key)
    if (!id) return "unknown"
    var on = !root.opensAtLogin(id)
    root.loginApps = on ? root.loginApps.concat([id]) : root.loginApps.filter(function(other) { return other !== id })
    root.saveState()
    return on ? "opens at login" : "does not open at login"
  }

  // Once for each Hyprland session: the shell itself restarts during one, and
  // must not open everything again.
  Process {
    id: loginJob
    command: ["sh", "-c", "f=\"$XDG_RUNTIME_DIR/dotfiles-dock-login-$HYPRLAND_INSTANCE_SIGNATURE\"; [ ! -e \"$f\" ] && touch \"$f\""]
    onExited: function(code) { if (code === 0) loginTimer.start() }
  }

  Timer {
    id: loginTimer
    // The apps are known and the bar's tray is up by then.
    interval: 1500
    onTriggered: root.loginApps.forEach(function(id) {
      if (!root.isRunning(id)) root.launchEntry(root.desktopEntryForId(id))
    })
  }

  function setPlaces(value) {
    root.places = value === true || value === "true"
    root.saveState()
    return root.places ? "shown" : "hidden"
  }

  // Minimized windows, which wait at the end of the dock.
  readonly property var minimizedWindows: {
    var out = []
    for (var i = 0; i < root.items.length; i++)
      for (var j = 0; j < root.items[i].windows.length; j++)
        if (root.items[i].windows[j].minimized)
          out.push(Object.assign({ app: root.items[i].key }, root.items[i].windows[j]))
    return out
  }

  function fullAddress(window) {
    var address = String(window && window.address || "")
    return address.indexOf("0x") === 0 ? address : "0x" + address
  }

  function minimize(item) {
    root.minimizeWindows((item ? item.windows : []).filter(function(window) { return !window.minimized }).map(root.fullAddress))
  }

  // For the shortcut. Anything but "ok" leaves the window to the helper.
  function minimizeActive() {
    var active = Hyprland.activeToplevel
    if (!root.dockEnabled || root.minimizeEffect === "off" || !active) return "off"
    var workspace = active.workspace
    if (!workspace || workspace.id < 1) return "off"
    root.minimizeWindows([root.fullAddress(active)])
    return "ok"
  }

  // "genie", "scale" or "off".
  property string minimizeEffect: "genie"
  // Windows on their way, by address, and where each was before it went.
  property var flights: ({})
  property var homes: ({})

  function setMinimizeEffect(value) {
    if (["genie", "scale", "off"].indexOf(value) < 0) return "invalid"
    root.minimizeEffect = value
    root.saveState()
    return value
  }

  function isFlying(window) {
    return root.flights[root.fullAddress(window)] === true
  }

  function setFlying(address, on) {
    var next = Object.assign({}, root.flights)
    if (on) next[address] = true
    else delete next[address]
    root.flights = next
  }

  function landed(address) {
    root.setFlying(address, false)
  }

  function parkNow(addresses) {
    if (addresses.length > 0)
      Quickshell.execDetached(["sh", "-c", "for a; do dotfiles-window-minimize \"$a\"; done", "sh"].concat(addresses))
  }

  function minimizeWindows(addresses) {
    addresses = addresses.filter(function(address) { return root.flights[address] !== true })
    if (addresses.length === 0) return
    if (root.minimizeEffect === "off" || placesJob.running) {
      root.parkNow(addresses)
      return
    }
    placesJob.addresses = addresses
    placesJob.running = true
  }

  // Where the windows are right now, which Quickshell only knows as of its last
  // refresh.
  Process {
    id: placesJob
    property var addresses: []
    command: ["hyprctl", "-j", "clients"]
    stdout: StdioCollector {
      onStreamFinished: {
        var clients = []
        try { clients = JSON.parse(text) } catch (e) {}
        placesJob.addresses.forEach(function(address) {
          if (!root.sendOff(address, clients.filter(function(client) { return client.address === address })[0]))
            root.parkNow([address])
        })
      }
    }
  }

  function genieOn(monitorId) {
    for (var i = 0; i < genies.instances.length; i++) {
      var monitor = Hyprland.monitorFor(genies.instances[i].screen)
      if (monitor && monitor.id === monitorId) return { overlay: genies.instances[i], monitor: monitor }
    }
    return null
  }

  function toplevelAt(address) {
    var list = Hyprland.toplevels.values
    for (var i = 0; i < list.length; i++) if (root.fullAddress(list[i]) === address) return list[i].wayland
    return null
  }

  function sendOff(address, client) {
    var toplevel = root.toplevelAt(address)
    var place = client ? root.genieOn(client.monitor) : null
    // One that is not in view, or covers the dock, just goes.
    if (!toplevel || !place || client.fullscreen >= 2 || !place.monitor.activeWorkspace
        || place.monitor.activeWorkspace.id !== client.workspace.id) return false
    var from = Qt.rect(client.at[0] - place.monitor.x, client.at[1] - place.monitor.y, client.size[0], client.size[1])
    var homes = Object.assign({}, root.homes)
    homes[address] = from
    root.homes = homes
    root.setFlying(address, true)
    Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", window = \"address:" + address + "\" })")
    place.overlay.fly(address, toplevel, from, false, function() {
      root.parkNow([address])
      root.scheduleNoAnimUnset(address)
    })
    return true
  }

  // The window's place in the dock on a screen, or the middle of the dock's
  // edge when the dock is out of sight there.
  function slotRect(screen, address) {
    var target = root.dockOn(screen)
    var rect = target ? target.parkedRect(address) : null
    if (rect) return rect
    var size = 24
    return Qt.rect(root.position === "left" ? 0 : root.position === "right" ? screen.width - size : (screen.width - size) / 2,
      root.vertical ? (screen.height - size) / 2 : root.position === "top" ? 0 : screen.height - size, size, size)
  }

  readonly property string downloadsPath: Quickshell.env("XDG_DOWNLOAD_DIR") || Quickshell.env("HOME") + "/Downloads"
  readonly property string trashPath: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/Trash/files"
  property int trashCount: 0
  // The newest downloads, and how many there are in all.
  property var newest: []
  property int downloadsCount: 0

  // The models do not announce a new count themselves.
  function countTrash() {
    root.trashCount = String(trashModel.folder) === root.fileUrl(root.trashPath) ? trashModel.count : 0
  }

  function listDownloads() {
    var out = []
    for (var i = 0; i < Math.min(16, downloadsModel.count); i++)
      out.push({
        name: String(downloadsModel.get(i, "fileName")),
        path: String(downloadsModel.get(i, "filePath")),
        folder: downloadsModel.get(i, "fileIsDir") === true
      })
    root.downloadsCount = downloadsModel.count
    if (JSON.stringify(out) !== JSON.stringify(root.newest)) root.newest = out
  }


  function fileUrl(path) {
    return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
  }

  function pathOf(url) {
    var text = String(url)
    return text.indexOf("file://") === 0 ? decodeURIComponent(text.slice(7)) : ""
  }

  function filesIn(drop) {
    var paths = []
    for (var i = 0; i < drop.urls.length; i++) {
      var path = root.pathOf(drop.urls[i])
      if (path) paths.push(path)
    }
    return paths
  }

  FolderListModel {
    id: downloadsModel
    folder: root.fileUrl(root.downloadsPath)
    showDirs: true
    showDirsFirst: false
    sortField: FolderListModel.Time
    onStatusChanged: Qt.callLater(root.listDownloads)
    onRowsInserted: Qt.callLater(root.listDownloads)
    onRowsRemoved: Qt.callLater(root.listDownloads)
    onModelReset: Qt.callLater(root.listDownloads)
    onLayoutChanged: Qt.callLater(root.listDownloads)
    onDataChanged: Qt.callLater(root.listDownloads)
  }

  // A folder that is not there cannot be watched.
  Process {
    running: true
    command: ["sh", "-c", "umask 077; mkdir -p \"$1/files\" \"$1/info\"", "sh", root.trashPath.replace(/\/files$/, "")]
    onExited: trashModel.folder = root.fileUrl(root.trashPath)
  }

  FolderListModel {
    id: trashModel
    showDirs: true
    showHidden: true
    onStatusChanged: Qt.callLater(root.countTrash)
    onRowsInserted: Qt.callLater(root.countTrash)
    onRowsRemoved: Qt.callLater(root.countTrash)
    onModelReset: Qt.callLater(root.countTrash)
    onLayoutChanged: Qt.callLater(root.countTrash)
    onDataChanged: Qt.callLater(root.countTrash)
  }

  function openPath(path) {
    AppLaunch.run(["xdg-open", path])
  }

  // The Trash folder is only made when something is first thrown away.
  function openTrash() {
    AppLaunch.run(["sh", "-c", "mkdir -p \"$1\" && exec xdg-open \"$1\"", "sh", root.trashPath])
  }

  function trashFiles(paths) {
    if (paths.length > 0) trashJob.start(["gio", "trash", "--"].concat(paths), "Could not move to the Trash")
  }

  function emptyTrash() {
    trashJob.start(["gio", "trash", "--empty"], "Could not empty the Trash")
  }

  Process {
    id: trashJob
    property string failure: ""
    property var queued: []
    function start(command, failure) {
      if (running) {
        queued = queued.concat([[command, failure]])
        return
      }
      trashJob.failure = failure
      trashJob.command = command
      running = true
    }
    stderr: StdioCollector { id: trashErrors }
    onExited: function(code) {
      // The folder may only just have come to be, which its watcher misses.
      trashModel.folder = ""
      trashModel.folder = root.fileUrl(root.trashPath)
      if (code !== 0)
        Quickshell.execDetached(["notify-send", "-a", "Dock", "--", trashJob.failure, String(trashErrors.text || "").trim()])
      if (queued.length === 0) return
      var next = queued[0]
      queued = queued.slice(1)
      Qt.callLater(function() { trashJob.start(next[0], next[1]) })
    }
  }

  function canOpen(item) {
    return DockModel.commandWith(root.entryFor(item), []) !== null
  }

  // Files dropped on an app open in it.
  function openWith(item, paths) {
    var entry = root.entryFor(item)
    var command = DockModel.commandWith(entry, paths)
    if (!command || paths.length === 0) return
    root.noteLaunch(item)
    AppLaunch.entry({ command: command, runInTerminal: entry.runInTerminal, workingDirectory: entry.workingDirectory })
  }

  function setEnabled(value) {
    root.dockEnabled = value === true
    root.saveState()
    if (!root.dockEnabled) root.restoreMinimizedWindows()
    return root.dockEnabled ? "enabled" : "disabled"
  }

  function toggleEnabled() {
    return root.setEnabled(!root.dockEnabled)
  }

  function restoreMinimizedWindows() {
    // Minimized windows are moved back to their original workspace by the
    // helper bound to the minimize shortcut when the dock is turned off.
    Quickshell.execDetached(["sh", "-c", "command -v dotfiles-window-minimize >/dev/null 2>&1 && dotfiles-window-minimize restore-all || true"])
  }

  // Entries that can claim a terminal app's window: those run in a terminal,
  // and those that hand the terminal an app id of their own.
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  // Entries that name a web app's window, which can claim that app's other
  // windows.
  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  function desktopEntryForId(id) {
    var key = String(id || "")
    if (!key) return null
    return DesktopEntries.byId(key) || DesktopEntries.byId(key + ".desktop") || null
  }

  function entryForAppId(appId) {
    var direct = root.desktopEntryForId(appId)
    if (direct) return direct
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries) || DockModel.webAppEntryId(appId, root.webAppEntries)
    return id ? root.desktopEntryForId(id) : null
  }

  // A pinned app that is not installed has nothing to launch, so it is left
  // out until it is, unless a running window still carries its app id.
  // Windows are matched to the desktop entry that claims them.
  readonly property var items: {
    var appsRevision = DesktopEntries.applications.values.length
    var toplevels = Hyprland.toplevels.values
    var runningAppIds = {}
    for (var t = 0; t < toplevels.length; t++) {
      var wl = toplevels[t].wayland
      if (wl && wl.appId) runningAppIds[DockModel.normalizeId(wl.appId)] = true
    }
    var pinned = (root.pendingPins || DockModel.pinnedIds(dockConfig, defaultDockConfig)).filter(function(id) {
      return !!root.desktopEntryForId(id) || runningAppIds[id] === true
    })

    var windows = []
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i].wayland
      if (!toplevel || !toplevel.appId) continue
      var workspace = toplevels[i].workspace
      var minimized = !!workspace && DockModel.isMinimizedWorkspace(workspace.name)
      // A dialog belongs to its parent's window and has no place of its own,
      // unless it is minimized: the dock is then the only way back to it.
      if (toplevel.parent && !minimized) continue
      var entry = root.entryForAppId(toplevel.appId)
      windows.push({
        key: entry ? DockModel.standInKey(entry.id, entry.categories, pinned) : DockModel.normalizeId(toplevel.appId),
        hasEntry: !!entry && !entry.noDisplay,
        workspaceId: workspace ? workspace.id : -1,
        minimized: minimized,
        address: toplevels[i].address,
        toplevel: toplevel
      })
    }

    return DockModel.orderItems(DockModel.buildItems(pinned, windows), root.order)
  }

  readonly property var itemsByKey: {
    var byKey = {}
    for (var i = 0; i < root.items.length; i++) byKey[root.items[i].key] = root.items[i]
    return byKey
  }

  function itemFor(key) {
    return root.itemsByKey[key] || null
  }

  function itemForId(id) {
    return root.itemFor(DockModel.normalizeId(id))
  }

  function isRunning(id) {
    var item = root.itemForId(id)
    return !!(item && item.windows && item.windows.length > 0)
  }

  // The dock's slots follow this model rather than the items list itself, so
  // a slot survives a window opening or closing instead of being rebuilt
  // under the pointer, and a reorder moves slots rather than replacing them.
  property alias itemModel: itemModel

  ListModel { id: itemModel }

  onItemsChanged: {
    syncItemModel()
    Qt.callLater(root.countUnread)
  }

  function shownKeys() {
    return root.items.map(function(item) { return item.key })
  }

  function syncItemModel() {
    var keys = root.items.map(function(item) { return item.key })
    for (var i = 0; i < keys.length; i++) {
      if (i < itemModel.count && itemModel.get(i).key === keys[i]) continue
      var found = -1
      for (var j = i + 1; j < itemModel.count; j++) {
        if (itemModel.get(j).key === keys[i]) { found = j; break }
      }
      if (found >= 0) itemModel.move(found, i, 1)
      else itemModel.insert(i, { key: keys[i] })
    }
    if (itemModel.count > keys.length) itemModel.remove(keys.length, itemModel.count - keys.length)
    root.settleLaunches()
  }

  // An app launched from the dock bounces until a new window of it shows up
  // or ten seconds pass.
  property var launches: ({})
  readonly property int launchTimeout: 10000

  function isLaunching(key) {
    return root.launches[key] !== undefined
  }

  function settleLaunches() {
    var next = {}
    var changed = false
    var now = Date.now()
    for (var key in root.launches) {
      var launch = root.launches[key]
      var item = root.itemsByKey[key]
      var windows = item ? item.windows.length : 0
      if (windows > launch.windows || now - launch.at > root.launchTimeout) changed = true
      else next[key] = launch
    }
    if (changed) root.launches = next
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: root.settleLaunches()
  }

  function entryFor(item) {
    return item ? root.desktopEntryForId(item.key) : null
  }

  function iconFor(item) {
    var entry = entryFor(item)
    var candidates = DockModel.iconCandidates(entry ? entry.icon : "", item ? item.key : "")
    if (root.appLibrary) return root.appLibrary.iconSource(candidates)
    for (var i = 0; i < candidates.length; i++) {
      var themed = Quickshell.iconPath(candidates[i], true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function nameFor(item) {
    var entry = entryFor(item)
    return entry && entry.name ? entry.name : item ? item.key : ""
  }

  // What the app can do besides open, such as a private window. A plain new
  // window is a row of the dock's own.
  function actionsFor(item) {
    var entry = entryFor(item)
    var actions = entry && entry.actions ? entry.actions : []
    var out = []
    for (var i = 0; i < actions.length && out.length < 5; i++) {
      if (actions[i].name && !/^(open )?(a )?new window$/i.test(actions[i].name)) out.push(actions[i])
    }
    return out
  }

  // Unread notifications by app. Looking at the app counts as seeing them; the
  // bar's own count is left alone.
  property var unread: ({})
  property var seenCards: []

  function countUnread() {
    var cards = NotifState.unreadCards
    var seen = root.seenCards.filter(function(card) { return cards.indexOf(card) >= 0 })
    var fresh = cards.filter(function(card) { return seen.indexOf(card) < 0 })
    var next = {}
    for (var i = 0; i < root.items.length && fresh.length > 0; i++) {
      var item = root.items[i]
      var entry = root.entryFor(item)
      var names = [item.key, entry ? entry.name : "", entry ? entry.startupClass : "", entry ? entry.icon : ""]
      var mine = fresh.filter(function(card) { return DockModel.unreadFor(names, [card]) > 0 })
      if (mine.length === 0) continue
      if (item.windows.some(function(window) { return window.toplevel === ToplevelManager.activeToplevel }))
        seen = seen.concat(mine)
      else next[item.key] = mine.length
    }
    root.seenCards = seen
    if (JSON.stringify(next) !== JSON.stringify(root.unread)) root.unread = next
  }

  Connections {
    target: NotifState
    function onUnreadCardsChanged() { Qt.callLater(root.countUnread) }
  }
  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() { Qt.callLater(root.countUnread) }
  }

  function cycle(item, step) {
    if (!item || item.windows.length === 0) return
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    var index = DockModel.cycleWindow(item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.toplevel.activated }
    }), workspaceId, step)
    if (index >= 0) root.bringForward(item.windows[index])
  }

  function launchAction(item, action) {
    root.noteLaunch(item)
    AppLaunch.entry(action)
  }

  function noteLaunch(item) {
    var next = Object.assign({}, root.launches)
    next[item.key] = { at: Date.now(), windows: item.windows.length }
    root.launches = next
  }

  function launch(item) {
    var entry = entryFor(item)
    if (!entry) return
    root.noteLaunch(item)
    root.launchEntry(entry)
  }

  function launchEntry(entry) {
    if (entry && root.appLibrary) root.appLibrary.launch(entry.id, entry.name)
  }

  function activate(item) {
    if (!item) return
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    var mode = root.appLibrary ? root.appLibrary.dockClickMode(item.key) : ""
    var index = DockModel.pickClickWindow(mode, item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.toplevel.activated }
    }), workspaceId)
    if (index < 0) {
      root.launch(item)
      return
    }
    root.bringForward(item.windows[index])
  }

  property var pendingNoAnimUnsets: []

  function scheduleNoAnimUnset(address) {
    if (pendingNoAnimUnsets.indexOf(address) < 0)
      pendingNoAnimUnsets = pendingNoAnimUnsets.concat([address])
    noAnimUnsetTimer.restart()
  }

  function flushNoAnimUnsets() {
    noAnimUnsetTimer.stop()
    var addresses = pendingNoAnimUnsets
    pendingNoAnimUnsets = []
    if (!Hyprland.usingLua) return
    for (var i = 0; i < addresses.length; i++)
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", window = \"address:" + addresses[i] + "\" })")
  }

  // If the dock is disabled or reloaded within 400ms of restoring a minimized
  // window, flush pending resets immediately so no_anim isn't left stuck on.
  Component.onDestruction: flushNoAnimUnsets()

  Timer {
    id: noAnimUnsetTimer
    interval: 400
    repeat: false
    onTriggered: root.flushNoAnimUnsets()
  }

  // A minimized window first comes back to the workspace in front of the user.
  function bringForward(window) {
    if (window.minimized && Hyprland.usingLua && root.minimizeEffect !== "off") {
      var home = root.fullAddress(window)
      if (root.flights[home]) return
      var place = Hyprland.focusedMonitor ? root.genieOn(Hyprland.focusedMonitor.id) : null
      if (place && window.toplevel) {
        var screen = place.overlay.screen
        var from = root.homes[home] || Qt.rect(screen.width * 0.15, screen.height * 0.15, screen.width * 0.7, screen.height * 0.7)
        root.setFlying(home, true)
        place.overlay.fly(home, window.toplevel, from, true, function() { root.focusWindow(window) })
        return
      }
    }
    root.focusWindow(window)
  }

  function focusWindow(window) {
    var address = String(window.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    if (!/^0x[0-9a-f]+$/i.test(address)) {
      window.toplevel.activate()
      return
    }
    if (!Hyprland.usingLua) {
      var monitor = Hyprland.focusedMonitor
      var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      if (window.minimized) {
        if (!(workspace >= 1)) return
        Hyprland.dispatch("movetoworkspacesilent " + workspace + ",address:" + address)
      }
      Hyprland.dispatch("focuswindow address:" + address)
      return
    }
    var target = "window = \"address:" + address + "\""
    if (window.minimized) {
      var monitor = Hyprland.focusedMonitor
      var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      if (!(workspace >= 1)) return
      // A restored window is simply there again, without animating in.
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + workspace + "\", " + target + " })")
      scheduleNoAnimUnset(address)
    }
    // The pointer stays on the dock, for the next click or turn of the wheel.
    // Raising a floating window also changes the order cycle_next walks.
    Hyprland.dispatch(`function()
      local window = hl.get_window("address:${address}")
      if not window then return end
      local still = hl.get_config("cursor.no_warps")
      hl.config({ cursor = { no_warps = true } })
      local ok, problem = pcall(hl.dispatch, hl.dsp.focus({ window = window }))
      hl.config({ cursor = { no_warps = still } })
      if not ok then error(problem) end
      if window.floating then
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
      end
    end`)
  }

  function quit(item) {
    if (!item) return
    var windows = item.windows.slice()
    for (var i = 0; i < windows.length; i++) windows[i].toplevel.close()
  }

  readonly property bool gridOpen: appGrid.opened
  readonly property bool opened: root.gridOpen
  signal closed()

  onGridOpenChanged: {
    if (!root.gridOpen) root.closed()
  }

  function openApps() {
    appGrid.open()
    return "ok"
  }

  function closeApps() {
    if (appGrid.opened) appGrid.close()
    return "ok"
  }

  function toggleApps() {
    return appGrid.opened ? root.closeApps() : root.openApps()
  }

  // PluginHost open/close contract: `plugins toggle dock` toggles the app
  // grid; payload "dock" toggles the dock itself.
  function open(payload) {
    if (String(payload || "") === "dock")
      return root.toggleEnabled()
    return root.openApps()
  }

  function close() {
    return root.closeApps()
  }

  function toggle() {
    return root.toggleApps()
  }

  readonly property var pinnedKeys: root.pendingPins || DockModel.pinnedIds(root.dockConfig, root.defaultDockConfig)

  function isPinned(key) {
    return root.pinnedKeys.indexOf(DockModel.normalizeId(key)) >= 0
  }

  // Moves an app to a slot in the dock's order, pinning it there; the pins are
  // saved in the new order. The index counts the slots once the app has left
  // its own.
  function placeAt(key, index) {
    if (!key) return
    root.order = DockModel.orderWithKeyAt(root.shownKeys(), key, index)
    var pinned = {}
    root.pinnedKeys.forEach(function(other) { pinned[other] = true })
    pinned[key] = true
    root.savePins(DockModel.pinsInOrder(root.order, pinned, root.pinnedKeys))
  }

  // A reorder shows at once; the saved state catches up after.
  function savePins(pins) {
    var next = root.normalizePinnedList(pins)
    root.pendingPins = next
    root.pinned = next
    root.saveState()
  }

  function moveItem(fromIndex, toIndex) {
    if (fromIndex !== toIndex) root.placeAt(root.shownKeys()[fromIndex], toIndex)
  }

  // An app dropped before the slot at index, counted as the slots stand.
  function pinAt(key, index) {
    var from = root.shownKeys().indexOf(key)
    root.placeAt(key, from >= 0 && from < index ? index - 1 : index)
  }

  // Keeping an app in the dock puts it at the end; taking one out leaves it in
  // its slot while it still runs.
  function setPinned(key, pinned) {
    if (!key) return
    if (pinned) {
      root.placeAt(key, root.shownKeys().length)
    } else {
      root.savePins(root.pinnedKeys.filter(function(other) { return other !== key }))
    }
  }

  function togglePin(id) {
    var key = DockModel.normalizeId(id)
    if (!key) return "unpinned"
    var next = !root.isPinned(key)
    root.setPinned(key, next)
    return next ? "pinned" : "unpinned"
  }

  function pinApp(id) {
    var key = DockModel.normalizeId(id)
    if (!key) return "unpinned"
    root.setPinned(key, true)
    return "pinned"
  }

  function unpinApp(id) {
    var key = DockModel.normalizeId(id)
    if (!key) return "unpinned"
    root.setPinned(key, false)
    return "unpinned"
  }

  function reorderPin(id, targetIndex) {
    var key = DockModel.normalizeId(id)
    var keys = root.pinnedKeys.slice()
    var from = keys.indexOf(key)
    if (from < 0) return "not pinned"
    keys.splice(from, 1)
    var target = Math.max(0, Math.min(keys.length, Number(targetIndex) || 0))
    keys.splice(target, 0, key)
    if (keys.join("\u0000") === root.pinnedKeys.join("\u0000")) return "unchanged"
    root.order = DockModel.orderWithKeyAt(root.shownKeys(), key, target)
    root.savePins(keys)
    return "moved"
  }

  Component.onCompleted: {
    Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")])
    dockFile.reload()
    syncItemModel()
  }

  FileView {
    id: dockFile
    path: root.statePath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadState(text())
    onLoadFailed: root.loadState("")
    onFileChanged: reload()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      // Hyprland's window and workspace lists do not follow fullscreen on
      // their own.
      if (name === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
    }
  }

  // An app dragged out of the app grid: the grid holds the pointer and
  // reports where it is, and the dock on that screen shows where it would land.
  function dockOn(screen) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) return windows[i]
    }
    return null
  }

  function moveExternalDrag(screen, x, y) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) windows[i].moveExternalDrag(x, y)
      else windows[i].endExternalDrag()
    }
  }

  function dropExternalDrag(screen, x, y, key) {
    var target = root.dockOn(screen)
    if (target) target.dropExternalDrag(x, y, key)
    root.endExternalDrag()
  }

  function endExternalDrag() {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) windows[i].endExternalDrag()
  }

  Variants {
    id: docks
    model: Quickshell.screens

    delegate: Component {
      DockWindow {
        required property var modelData

        screen: modelData
        dock: root
      }
    }
  }

  Variants {
    id: genies
    model: Quickshell.screens

    delegate: Component {
      DockGenie {
        required property var modelData

        screen: modelData
        dock: root
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DockMovePreview {
        required property var modelData

        screen: modelData
        showOn: modelData
        dock: root
      }
    }
  }

  AppGrid {
    id: appGrid
    appLibrary: root.appLibrary
    dock: root
  }
}
