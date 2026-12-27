// The dock's state that does not need Quickshell: where it sits, which apps it
// shows, and which window a click brings forward.

var POSITIONS = ["top", "bottom", "left", "right"]

function normalizePosition(value) {
  var position = String(value || "").trim().toLowerCase()
  return POSITIONS.indexOf(position) >= 0 ? position : "bottom"
}

// When the dock is out: always, until the workspace has a window, only while
// the pointer is at its edge, or never. A config from before this setting said
// autohide instead, which hid it always.
var VISIBILITIES = ["always", "first-app", "hidden", "off"]

function normalizeVisibility(value, autohide) {
  var visibility = String(value || "").trim().toLowerCase()
  if (VISIBILITIES.indexOf(visibility) >= 0) return visibility
  return autohide === true ? "hidden" : "first-app"
}

// The screen edge a point is closest to, for the dock dragged by its apps
// button. The bar's edge is left out: the dock would sit on top of the bar.
function nearestEdge(x, y, width, height, excluded) {
  var distances = { left: x, right: width - x, top: y, bottom: height - y }
  var best = ""
  for (var i = 0; i < POSITIONS.length; i++) {
    var edge = POSITIONS[i]
    if (edge === excluded) continue
    if (!best || distances[edge] < distances[best]) best = edge
  }
  return best
}

function isVertical(position) {
  var normalized = normalizePosition(position)
  return normalized === "left" || normalized === "right"
}

function normalizeId(value) {
  var id = String(value || "").trim()
  if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
  return id
}

function pinnedIds(dockConfig, defaultsConfig) {
  var source = dockConfig && Array.isArray(dockConfig.pinned) ? dockConfig.pinned
    : (defaultsConfig && Array.isArray(defaultsConfig.pinned) ? defaultsConfig.pinned : [])
  var ids = []
  for (var i = 0; i < source.length; i++) {
    var id = normalizeId(source[i])
    if (id && ids.indexOf(id) === -1) ids.push(id)
  }
  return ids
}

// Only app windows on regular workspaces belong in the dock. Helpers without a
// visible desktop entry, such as the agent window, and anything parked on a
// special workspace, such as the scratchpad, stay out of it. A minimized window
// always belongs, entry or not, since the dock is the only way back to it.
function isDockWindow(window) {
  if (!window || !window.key) return false
  if (window.minimized === true) return true
  return window.hasEntry === true && window.workspaceId >= 1
}

// Minimizing moves a window to this special workspace, and the dock brings it
// back.
var MINIMIZED_WORKSPACE = "special:minimized"

function isMinimizedWorkspace(name) {
  return String(name || "") === MINIMIZED_WORKSPACE
}

// A terminal app's window carries the app id its launcher gave the terminal,
// which no desktop entry names as its class. The entry that passes that app id
// claims it. Entries are { id, execString, command, runInTerminal }.
function claimingEntryId(appId, entries) {
  var id = String(appId || "")
  if (!id) return ""
  var list = entries || []
  var flag = "--app-id=" + id
  for (var i = 0; i < list.length; i++) {
    var words = String(list[i].execString || "").split(/\s+/)
    if (words.indexOf(flag) >= 0) return list[i].id
  }
  return ""
}

// A web app's window is named after the address it opened at, and its launcher
// names only the window the app starts at. One opened further into the app,
// such as HEY's compose window from an email link or a Zoom meeting, is no
// entry's class, so the entry whose own window is on the same host claims it.
// Entries are { id, startupClass }.
function webAppEntryId(appId, entries) {
  var id = String(appId || "")
  var end = id.indexOf("__")
  if (id.indexOf("chrome-") !== 0 || end <= "chrome-".length) return ""
  var host = id.slice(0, end + 2)
  var list = entries || []
  for (var i = 0; i < list.length; i++) {
    if (String(list[i].startupClass || "").indexOf(host) === 0) return list[i].id
  }
  return ""
}

// Icon names to try for a dock slot in order: the claiming entry's icon if it
// has one, else the window's app id.
function iconCandidates(entryIcon, key) {
  var icon = String(entryIcon || "").trim()
  if (icon) return [icon]
  var id = String(key || "").trim()
  if (!id) return []
  return [id]
}

// Kept as the single place that maps a window's desktop id to the slot that
// represents it. Pinned apps use their own desktop entry ids here.
function standInKey(key, categories, pinned) {
  return key
}

// Pinned apps come first, in pin order, whether or not they run. Running apps
// that are not pinned follow in the order their first window appeared. Each
// window is { key, hasEntry, workspaceId, ... } where key is the desktop id of
// the entry that claims it.
function buildItems(pinned, windows) {
  var items = []
  var byKey = {}

  function itemFor(key, isPinned) {
    if (!byKey[key]) {
      byKey[key] = { key: key, pinned: isPinned, windows: [] }
      items.push(byKey[key])
    }
    return byKey[key]
  }

  for (var i = 0; i < (pinned || []).length; i++) {
    if (pinned[i]) itemFor(pinned[i], true)
  }

  for (var j = 0; j < (windows || []).length; j++) {
    var window = windows[j]
    if (isDockWindow(window)) itemFor(window.key, false).windows.push(window)
  }

  return items
}

// Puts the items in the dock's own order, which the dock keeps for the
// session: an app keeps its slot while it stays in the dock, and an app that
// joins goes at the end. Items the order does not know yet follow in the order
// buildItems gave them.
function orderItems(items, order) {
  var byKey = {}
  for (var i = 0; i < (items || []).length; i++) byKey[items[i].key] = items[i]
  var result = []
  var placed = {}
  for (var j = 0; j < (order || []).length; j++) {
    var key = order[j]
    if (byKey[key] && !placed[key]) {
      result.push(byKey[key])
      placed[key] = true
    }
  }
  for (var k = 0; k < (items || []).length; k++) {
    if (!placed[items[k].key]) result.push(items[k])
  }
  return result
}

// Whether the session order still shows the pins in the order they are saved
// in. Pins set from outside the dock, such as a reset to the defaults, can
// disagree with it.
function orderKeepsPins(order, pins) {
  var items = (pins || []).map(function(key) { return { key: key } })
  var shown = orderItems(items, order)
  for (var i = 0; i < shown.length; i++) {
    if (shown[i].key !== pins[i]) return false
  }
  return true
}

// The order with key moved to index, counted once key has left its old slot.
function orderWithKeyAt(order, key, index) {
  var keys = (order || []).filter(function(other) { return other !== key })
  keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key)
  return keys
}

// Where a dragged icon lands: its own slot moved by however many slots the
// pointer has travelled, kept within the dock.
function dropIndex(fromIndex, offset, slotSize, count) {
  if (count <= 0 || !(slotSize > 0)) return fromIndex
  var target = fromIndex + Math.round(offset / slotSize)
  return Math.max(0, Math.min(count - 1, target))
}

// The pins to save for the dock's order: the pinned apps in that order, then
// pins the dock is not showing, because their app is not installed, as they
// were. pinned holds the pinned desktop ids as keys.
function pinsInOrder(order, pinned, allPinned) {
  var result = (order || []).filter(function(key) { return pinned[key] === true })
  for (var i = 0; i < (allPinned || []).length; i++) {
    if (result.indexOf(allPinned[i]) === -1 && (order || []).indexOf(allPinned[i]) === -1) result.push(allPinned[i])
  }
  return result
}

// The window a click on an app brings forward. Windows on the workspace in
// front of the user come first, then minimized ones, which come back to it,
// and only then those on other workspaces. Clicking again while one of them
// is focused moves on to the next in that order. Windows are
// { workspaceId, minimized, activated }.
function pickWindow(windows, workspaceId) {
  var list = windows || []
  if (list.length === 0) return -1

  function rank(window) {
    if (window.minimized) return 1
    return window.workspaceId === workspaceId ? 0 : 2
  }

  var order = list.map(function(window, index) { return index })
  order.sort(function(a, b) { return rank(list[a]) - rank(list[b]) || a - b })

  for (var i = 0; i < order.length; i++) {
    if (list[order[i]].activated) return order[(i + 1) % order.length]
  }
  return order[0]
}


// The window a click on the app brings forward, or -1 to launch it instead.
// An optional per-app mode can ask for a fresh window ("new") or for a window
// only from the workspace in front of the user ("workspace"). Either way a
// minimized window comes back first, since the dock is the only way back to
// it. Any other mode picks among all the app's windows.
function pickClickWindow(mode, windows, workspaceId) {
  var list = windows || []
  if (mode !== "new" && mode !== "workspace") return pickWindow(list, workspaceId)

  var candidates = []
  for (var i = 0; i < list.length; i++) {
    if (list[i].minimized || (mode === "workspace" && list[i].workspaceId === workspaceId)) candidates.push(i)
  }
  var picked = pickWindow(candidates.map(function(index) { return list[index] }), workspaceId)
  return picked < 0 ? -1 : candidates[picked]
}

// The slot the running apps start at, or -1. There is only a line to draw when
// every pinned app comes before every other.
function looseStart(items) {
  var list = items || []
  var first = -1
  for (var i = 0; i < list.length; i++) {
    if (!list[i].pinned && first < 0) first = i
    else if (list[i].pinned && first >= 0) return -1
  }
  return first > 0 ? first : -1
}

// The dock swelling around a pointer at this many slots along it. grow is how
// much the icon right under it gains, in pixels. Each icon has its scale and how
// far it moves to make room; before and after are how much longer the dock gets
// at either end. The point under the pointer stays where it is, so what is
// drawn there is what a click there hits.
function swell(at, count, grow, iconSize) {
  var wave = { scale: [], shift: [], edge: [], before: 0, after: 0 }
  var extra = [], total = 0, before = 0
  for (var i = 0; i < count; i++) {
    var more = grow * magnify(at - i - 0.5)
    extra.push(more)
    total += more
    before += more * Math.max(0, Math.min(1, at - i))
  }
  var sum = 0
  for (var j = 0; j < count; j++) {
    wave.scale.push(1 + extra[j] / iconSize)
    wave.edge.push(sum - before)
    wave.shift.push(sum + extra[j] / 2 - before)
    sum += extra[j]
  }
  wave.edge.push(sum - before)
  wave.before = before
  wave.after = total - before
  return wave
}

// The icon size that fits, at most the one asked for.
function fitIcon(wanted, room, count, inset) {
  return Math.max(20, Math.min(wanted, Math.floor(room / Math.max(1, count)) - inset * 2))
}

// An app's command with files to open, or null when it takes none.
function commandWith(entry, paths) {
  if (!entry || !entry.command || entry.command.length === 0) return null
  if (!/%[fFuU]/.test(String(entry.execString || ""))) return null
  var command = []
  for (var i = 0; i < entry.command.length; i++) command.push(String(entry.command[i]))
  return command.concat(paths)
}

// The icon for a file by its name.
function fileIcon(name, isFolder) {
  if (isFolder) return "folder"
  var end = String(name).toLowerCase().split(".").pop()
  var kinds = {
    "application-pdf": "pdf", "image-x-generic": "png jpg jpeg gif webp svg avif heic bmp",
    "video-x-generic": "mp4 mkv webm mov avi", "audio-x-generic": "mp3 flac wav ogg opus m4a",
    "package-x-generic": "zip tar gz xz zst 7z rar deb rpm iso appimage",
    "x-office-document": "doc docx odt rtf", "x-office-spreadsheet": "xls xlsx ods csv",
    "x-office-presentation": "ppt pptx odp", "text-x-script": "sh py js ts rs go lua nix"
  }
  for (var icon in kinds) if (kinds[icon].split(" ").indexOf(end) >= 0) return icon
  return "text-x-generic"
}

// How much an icon grows, 0 to 1, for a pointer this many slots away.
function magnify(slots) {
  var reach = 2.6
  var distance = Math.abs(slots)
  if (!(distance < reach)) return 0
  var wave = Math.cos(distance / reach * Math.PI / 2)
  return wave * wave
}

// The window scrolling over an app goes to: the next or previous one after the
// focused one, or the first a click would pick. -1 when there is none to go to.
function cycleWindow(windows, workspaceId, step) {
  var list = windows || []
  for (var i = 0; i < list.length; i++) {
    if (!list[i].activated) continue
    if (list.length === 1) return -1
    return (i + (step < 0 ? list.length - 1 : 1)) % list.length
  }
  return pickWindow(list, workspaceId)
}

// How many unread cards are an app's. names are the ones it goes by.
function unreadFor(names, cards) {
  var known = {}
  for (var i = 0; i < (names || []).length; i++) {
    var name = normalizeId(names[i]).toLowerCase()
    if (name) known["=" + name] = true
  }
  return (cards || []).filter(function(card) {
    return known["=" + normalizeId(card.app).toLowerCase()] === true
      || known["=" + normalizeId(card.icon).toLowerCase()] === true
  }).length
}

if (typeof module !== "undefined") {
  module.exports = {
    normalizePosition: normalizePosition,
    normalizeVisibility: normalizeVisibility,
    isVertical: isVertical,
    nearestEdge: nearestEdge,
    normalizeId: normalizeId,
    pinnedIds: pinnedIds,
    isDockWindow: isDockWindow,
    isMinimizedWorkspace: isMinimizedWorkspace,
    claimingEntryId: claimingEntryId,
    webAppEntryId: webAppEntryId,
    iconCandidates: iconCandidates,
    standInKey: standInKey,
    buildItems: buildItems,
    orderItems: orderItems,
    orderKeepsPins: orderKeepsPins,
    orderWithKeyAt: orderWithKeyAt,
    dropIndex: dropIndex,
    pinsInOrder: pinsInOrder,
    looseStart: looseStart,
    magnify: magnify,
    swell: swell,
    fitIcon: fitIcon,
    commandWith: commandWith,
    fileIcon: fileIcon,
    cycleWindow: cycleWindow,
    unreadFor: unreadFor,
    pickWindow: pickWindow,
    pickClickWindow: pickClickWindow
  }
}
