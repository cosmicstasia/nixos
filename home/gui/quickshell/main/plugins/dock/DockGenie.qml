import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

// Windows on their way into the dock and back. A picture of the window is laid
// over it, the window goes, and the picture is drawn into its place in the
// dock; coming back is the same the other way. Mapped only meanwhile.
PanelWindow {
  id: overlay

  property var dock: null
  property int flying: 0

  visible: flying > 0
  color: "transparent"
  WlrLayershell.namespace: "dotfiles-dock-genie"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  mask: Region {}
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  // from is the window's place on this screen. act parks the window or brings
  // it back; it is always called once, whatever becomes of the picture.
  function fly(address, toplevel, from, restoring, act) {
    overlay.flying++
    flight.createObject(overlay.contentItem, { address: address, toplevel: toplevel, from: from, restoring: restoring, act: act })
  }

  Component {
    id: flight

    Item {
      id: flown

      property string address: ""
      property var toplevel: null
      property rect from
      property rect to: overlay.dock.slotRect(overlay.screen, address)
      property bool restoring: false
      property var act: null
      property bool acted: false
      property bool started: false
      readonly property bool parked: overlay.dock.minimizedWindows.some(function(window) { return overlay.dock.fullAddress(window) === flown.address })

      anchors.fill: parent

      function perform() {
        if (acted) return
        acted = true
        act()
      }

      function finish() {
        perform()
        flown.destroy()
      }

      function start() {
        if (started) return
        started = true
        waiting.stop()
        motion.start()
      }

      Component.onDestruction: {
        perform()
        overlay.dock.landed(address)
        overlay.flying--
      }

      onParkedChanged: if (!restoring && acted && parked) Qt.callLater(flown.start)

      // Without a picture there is nothing to show; do without.
      Timer {
        id: waiting
        interval: 500
        running: true
        onTriggered: flown.acted && !flown.restoring && shot.hasContent ? flown.start() : flown.finish()
      }

      ScreencopyView {
        id: shot
        width: flown.from.width
        height: flown.from.height
        captureSource: flown.toplevel
        live: false
        onHasContentChanged: if (hasContent) shownTimer.start()
      }

      // Two frames, so the picture is up before the window goes.
      Timer {
        id: shownTimer
        interval: 34
        onTriggered: flown.restoring ? flown.start() : flown.perform()
      }

      ShaderEffectSource {
        id: picture
        sourceItem: shot
        hideSource: true
        visible: false
      }

      ShaderEffect {
        id: warp
        anchors.fill: parent
        visible: shot.hasContent
        property var source: picture
        property real progress: flown.restoring ? 1 : 0
        property real genie: flown.dockEffect === "genie" ? 1 : 0
        property real edge: ["bottom", "top", "left", "right"].indexOf(flown.dockEdge)
        // The dock is still making room as it sets off, and moves under the
        // pointer, so its place is looked up on the way.
        onProgressChanged: if (flown.started) flown.to = overlay.dock.slotRect(overlay.screen, flown.address)
        property rect from: flown.from
        property rect to: flown.to
        mesh: GridMesh { resolution: Qt.size(24, 48) }
        vertexShader: "shaders/genie.vert.qsb"
        fragmentShader: "shaders/genie.frag.qsb"
      }
      readonly property string dockEffect: overlay.dock.minimizeEffect
      readonly property string dockEdge: overlay.dock.position

      NumberAnimation {
        id: motion
        target: warp
        property: "progress"
        to: flown.restoring ? 0 : 1
        duration: DockStyle.duration(flown.dockEffect === "genie" ? 460 : 260)
        easing.type: flown.dockEffect === "genie" ? Easing.InOutSine : Easing.InOutCubic
        onFinished: {
          if (!flown.restoring) {
            flown.finish()
            return
          }
          // The window is behind the picture before that goes.
          flown.perform()
          landing.start()
        }
      }

      Timer {
        id: landing
        interval: 140
        onTriggered: flown.finish()
      }
    }
  }
}
