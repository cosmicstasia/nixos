// Short-lived restart cover (config "cover"), started by
// `quickshell-restart-cover` from quickshell.service's ExecStop before the
// main shell exits. Holds a still of each output over the desktop, then fades
// into the fresh main shell once it touches quickshell-main.ready. A timeout
// guarantees it can never get stuck if the new shell fails to start.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string readyPath: runtimeDir + "/quickshell-main.ready"
    readonly property string coverReadyPath: runtimeDir + "/quickshell-cover.ready"

    property real coverOpacity: 1
    property bool revealing: false
    property bool coverReadyWritten: false

    function reveal() {
        if (root.revealing)
            return;
        root.revealing = true;
        revealAnimation.start();
    }

    function notifyCoverReady() {
        if (root.coverReadyWritten)
            return;
        root.coverReadyWritten = true;
        Quickshell.execDetached(["touch", root.coverReadyPath]);
    }

    NumberAnimation {
        id: revealAnimation
        target: root
        property: "coverOpacity"
        to: 0
        duration: 320
        easing.type: Easing.OutCubic
        onFinished: Qt.quit()
    }

    // Tell the helper every output has a captured still, so the old shell can
    // be stopped without the desktop going bare. Fall back after 400ms in case
    // a compositor never reports hasContent.
    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            if (covers.instances.length > 0
                    && covers.instances.every(function(cover) { return cover.captured; })) {
                root.notifyCoverReady();
                running = false;
            }
        }
    }
    Timer {
        interval: 400
        running: true
        repeat: false
        onTriggered: root.notifyCoverReady()
    }

    // Hard upper bound: a restart that drags on, or a shell that failed to
    // start, loses the cover rather than holding a frozen image forever.
    Timer {
        interval: 4000
        running: true
        repeat: false
        onTriggered: root.reveal()
    }

    // Poll for the new shell's readiness file. 90ms keeps the handoff quick
    // while the cover is only alive for a few seconds at most.
    Timer {
        interval: 90
        running: true
        repeat: true
        onTriggered: {
            if (!readyProbe.running)
                readyProbe.running = true;
        }
    }

    Process {
        id: readyProbe
        command: ["sh", "-c", "test -e \"$1\"", "sh", root.readyPath]
        onExited: function(code) {
            if (code === 0)
                root.reveal();
        }
    }

    Variants {
        id: covers
        model: Quickshell.screens

        PanelWindow {
            id: coverWindow
            required property var modelData
            readonly property bool captured: still.hasContent

            screen: modelData
            visible: true
            color: "transparent"
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            // Top covers normal windows and the bar without living on the
            // Overlay layer (used by shell popups and the lock fade), so the
            // one-shot capture below cannot include the cover surface itself.
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell-restart-cover"

            ScreencopyView {
                id: still
                anchors.fill: parent
                captureSource: coverWindow.modelData
                paintCursor: false
                // One frame only: the cover surface is transparent until this
                // still has content, so later frames could never feed back
                // into themselves.
                live: false
                opacity: root.coverOpacity
            }
        }
    }
}
