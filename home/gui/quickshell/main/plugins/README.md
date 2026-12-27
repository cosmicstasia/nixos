# Quickshell shell plugins

The main Quickshell config (`config "main"`) discovers plugins from this
directory at startup. Every plugin is a directory containing `manifest.json`;
nothing is hardcoded in QML.

## Discovery

`services/PluginRegistry.qml` scans `plugins/*/manifest.json` with a small
`sh` glob helper (no fixed list), validates each manifest, and publishes it.
Adding a directory is enough; `qs -c main ipc call plugins rescan` re-runs the
scan without restarting the shell. The existing shell components are
registered as `builtin: true` manifests so tooling can see them; the plugin
host never re-instantiates built-ins (their code stays exactly where it is).

## Manifest

```json
{
  "schemaVersion": 1,
  "id": "reminders",
  "name": "Reminders",
  "version": "1.0.0",
  "author": "nixos-config",
  "description": "Reminder setup overlay",
  "kinds": ["overlay"],
  "entryPoint": "Reminders.qml",
  "keepLoaded": false,
  "barWidget": {
    "displayName": "Reminders",
    "defaultSection": "right",
    "defaultVisible": true
  }
}
```

| Field | Meaning |
| --- | --- |
| `id` | Unique id used by IPC, `shell.json` and bar layout entries. Safe path characters only. |
| `name` | Human-readable name. |
| `kinds` | One or more of `bar`, `bar-widget`, `panel`, `overlay`, `service`. |
| `entryPoint` | QML file relative to the plugin directory (a single file can also be named per kind with `entryPoints: { "barWidget": "...", "panel": "...", "service": "..." }`). |
| `builtin` | `true` for manifests describing existing shell files. Built-in `entryPoint`s are relative to the shell root (`home/gui/quickshell/main`). |
| `keepLoaded` | Keep a panel/overlay instance alive after its first summon (and keep services across a rescan). |
| `barWidget` | Optional bar metadata: `defaultSection` is `left`, `center` or `right`; `defaultAfter` names a widget to start next to instead; `defaultVisible` defaults to `true`, and setting it to `false` keeps the widget off the bar until `shell.json` places it in `bar.layout`. |
| `panel` | Optional panel metadata (title, size, etc.). |

Every discovered plugin is enabled by default, including the plugins shipped
with the shell; no `shell.json` entry is required. A plugin with `bar-widget`
gets its component loaded lazily into the bar and appears in the section named
by its manifest's `barWidget.defaultSection` unless `disabledPlugins[]` lists
it or the manifest sets `barWidget.defaultVisible: false`. Plugins inheriting
`Ui/BarWidget.qml` participate in SUPER+drag reordering like built-in widgets.
A plugin with `panel` or `overlay` is **only instantiated on first summon**:
`PluginRegistry` keeps a per-plugin `Loader` inactive until `open`/`toggle` is
called; `keepLoaded` keeps that Loader alive after it closes. Services are
mounted while enabled.

## Panel/overlay API

The entry point should extend `Ui/Panel.qml` (import `"../../Ui"` from a
plugin directory) or expose the same contract:

```qml
import QtQuick
import "../../Ui"

Panel {
    OverlayWindow {
        anchors.fill: parent
        shown: root.opened
        title: "Reminders"
        onDismissed: root.close()

        // panel content here
    }
}
```

`Panel` provides:

- properties `pluginId`, `pluginHost`, `manifest`, `payload`, `settings`
- `open(payload)`, `close()`, `toggle()`, `opened`, `closed()`
- `setting(name, fallback)`

`Ui/PopupCard.qml` is the shared theme-styled card (`Theme.base00` fill,
`Theme.base0D` border, `Theme.base05` text, `Theme.font`); `Ui/OverlayWindow.qml`
wraps it in a full-screen, click-through scrim with Escape dismissal.
`Ui/BarWidget.qml` is the base item for manifest bar widgets (injected `bar`,
`settings`, `pluginId`, `pluginHost`; `openPanel()`/`closePanel()` helpers).
Plugin files get the shell-root singletons (`Theme`, `Ui`, `NotifState`, ...) via
`import "../.."`; root QML files are declared in `home/gui/quickshell/main/qmldir`,
so list any new root singleton/component there.

A plugin with more than one QML file needs its own `qmldir` listing them, like
`dock` and `world-clock`. Plugins load under Quickshell's own address
(`qs:@/qs/...`) so that they share the shell's singletons instead of getting
copies, and a folder's other files are not found there without one.

## IPC

The shared target is `plugins`:

```sh
qs -c main ipc call plugins open <id>
qs -c main ipc call plugins close <id>
qs -c main ipc call plugins toggle <id>
qs -c main ipc call plugins call <id> <action>
qs -c main ipc call plugins list
qs -c main ipc call plugins rescan
```

`openPayload <id> <json>` and `togglePayload <id> <json>` pass a payload
string through to the plugin's `open(payload)`. `call` invokes a method on a
loaded panel/overlay, service or bar-widget instance and prints its return
value (`ok` for a void method, `unknown` if not loaded/no such method).

The bar widget host (`Bar.qml`) also registers plugin widget instances with the
registry, so `call` can reach a bar-widget-only plugin after it is on the bar.

## `shell.json`

`~/.config/quickshell/shell.json` is watched live by `ShellConfig.qml`:

```json
{
  "version": 1,
  "bar": {
    "layout": {
      "left":   ["reminders", { "id": "weather", "units": "C" }],
      "center": [],
      "right":  ["agents"]
    }
  },
  "plugins": ["weather"],
  "disabledPlugins": ["speedtest"]
}
```

- `disabledPlugins[]` turns off any discovered plugin (including a built-in)
  and hides its default bar widget.
- `plugins[]` is optional; it explicitly force-enables a plugin (even if it is
  also listed in `disabledPlugins[]`) and keeps room for per-plugin intent.
- `bar.layout.<left|center|right>` explicitly places plugin widgets or moves
  a plugin from its manifest default section, and can carry inline settings
  via object entries (read them with `setting()`).
- The persisted SUPER+drag layout in `~/.local/state/dotfiles/bar.json` always
  keeps priority for widget order and section. Unknown ids in `bar.json` are
  preserved rather than dropped, so a temporarily unavailable plugin keeps its
  saved position. `shell.json` and manifest defaults only add widgets the
  saved layout does not already place; new plugin defaults are appended to
  their section after the built-in defaults, whose order is unchanged.

## Bundled plugins

| Plugin id | Kinds | Entry points |
| --- | --- | --- |
| `reminders` | overlay | Timeline reminder setup (`reminder` helper) |
| `clipboard` | overlay | `cliphist` history with images, previews and password filtering |
| `weather` | panel, bar-widget | Open-Meteo forecast panel and compact bar chip |
| `monitor` | panel, bar-widget | Display icon for the bar; displays, scale, mode, rotation, mirroring and arrangement |
| `speedtest` | panel | LibreSpeed download/upload dials |
| `wifi-qr` | panel | Wi-Fi share QR overlay |
| `indicators` | bar-widget | Active-only status strip and microphone-reactive recording glow |
| `world-clock` | panel | Multi-timezone clocks, daylight strips and spinnable day/night globe |
| `agents` | panel, bar-widget | AI coding-agent limits, token usage and spend |
| `time-machine` | panel, bar-widget | Restic backup status, on-demand runs and snapshot restore browser |
| `dock` | service | Glass app dock with edge placement/settings and full-screen app grid |

Plugin state lives under `~/.local/state/dotfiles/` (for example
`elsewhen.json`, `dock.json`, `weather.json`) and is never written into the
repository. Service plugins may expose `open(payload)` / `close()` methods;
when present, `qs -c main ipc call plugins toggle <id>` drives that service
too (the dock uses this for its app-grid overlay, while `call dock
toggleEnabled` toggles the dock itself). The world-clock panel can be opened
with `plugins toggle world-clock` or by right-clicking the bar clock; the
agents panel/bar widget use `agent-usage`, and the dock uses Quickshell's
`DesktopEntries` and Hyprland toplevels without changing the `SUPER+SPACE`
launcher.
