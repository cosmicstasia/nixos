// Media player popup: album art, track info, seekable progress bar,
// previous/play-pause/next, shuffle/loop toggles and player switcher for all
// active MPRIS players. Opens from right-clicking the bar's media chip.
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

DetailPanel {
    id: root

    detailName: "media"
    panelWidth: 360

    readonly property var players: Mpris.players.values || []
    // Picked with the chips at the bottom; otherwise whatever is playing.
    property var chosen: null
    readonly property var player: players.includes(chosen) ? chosen
        : players.find(p => p.isPlaying) || players[0] || null
    onOpenedChanged: if (!opened)
        chosen = null
    property double livePosition: player ? player.position : 0

    Timer {
        interval: 500
        repeat: true
        running: root.opened && root.player !== null
        triggeredOnStart: true
        onTriggered: if (root.player)
            root.livePosition = root.player.position
    }

    Connections {
        target: root.player
        function onPositionChanged() {
            if (root.player)
                root.livePosition = root.player.position;
        }
    }

    function fmtTime(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const rem = String(s % 60).padStart(2, "0");
        return h > 0 ? (h + ":" + String(m).padStart(2, "0") + ":" + rem) : (m + ":" + rem);
    }

    function playerLabel(p) {
        if (!p)
            return "";
        return p.identity || p.desktopEntry || "Player";
    }

    component CtrlBtn: Rectangle {
        id: btn
        property string glyph: ""
        property bool active: false
        property bool primary: false
        property bool enabledBtn: true
        property int size: primary ? 40 : 32
        signal clicked()

        width: size
        height: size
        radius: size / 2
        color: primary
            ? (btnArea.containsMouse && enabledBtn ? Qt.lighter(Theme.base0D, 1.08) : Theme.base0D)
            : active ? Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.22)
            : btnArea.containsMouse && enabledBtn ? Theme.base02 : Theme.base01
        border.width: active && !primary ? 1 : 0
        border.color: Theme.base0D
        opacity: enabledBtn ? 1 : 0.4

        Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: btn.glyph
            color: btn.primary ? Theme.base00 : btn.active ? Theme.base0D : Theme.base05
            font.family: Theme.font
            font.pixelSize: btn.primary ? 18 : 14
        }
        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabledBtn
            onClicked: btn.clicked()
        }
    }

    Text {
        visible: root.player === null
        text: "Nothing playing"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 12
    }

    Column {
        visible: root.player !== null
        width: parent.width
        spacing: 12

        // ---- art + metadata -----------------------------------------------
        Item {
            width: parent.width
            height: 76

            Rectangle {
                id: artBox
                width: 76
                height: 76
                radius: 10
                clip: true
                color: Theme.base01
                border.width: 1
                border.color: Theme.base02

                Image {
                    id: artImg
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                }

                Text {
                    visible: artImg.status !== Image.Ready
                    anchors.centerIn: parent
                    text: "\u{f0384}"
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 28
                }
            }

            Column {
                anchors.left: artBox.right
                anchors.leftMargin: 12
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.player ? (root.player.trackTitle || "Unknown title") : ""
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 14
                    font.bold: true
                }
                Text {
                    textFormat: Text.PlainText
                    visible: text.length > 0
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.player ? (root.player.trackArtist || "") : ""
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                }
                Text {
                    textFormat: Text.PlainText
                    visible: text.length > 0
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.player ? (root.player.trackAlbum || root.playerLabel(root.player)) : ""
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }

        // ---- seekable progress bar ----------------------------------------
        Column {
            visible: root.player !== null && root.player.lengthSupported && root.player.length > 0
            width: parent.width
            spacing: 4

            Rectangle {
                id: seekTrack
                width: parent.width
                height: 6
                radius: 3
                color: Theme.base02

                readonly property real frac: root.player && root.player.length > 0
                    ? Math.max(0, Math.min(1, root.livePosition / root.player.length)) : 0

                Rectangle {
                    width: parent.width * seekTrack.frac
                    height: parent.height
                    radius: 3
                    color: Theme.base0D
                }

                Rectangle {
                    visible: root.player !== null && root.player.canSeek
                    x: parent.width * seekTrack.frac - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 12
                    radius: 6
                    color: Theme.base05
                    border.width: 2
                    border.color: Theme.base0D
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: root.player !== null && root.player.canSeek
                    onClicked: mouse => {
                        if (!root.player || !root.player.canSeek || seekTrack.width <= 0)
                            return;
                        const frac = Math.max(0, Math.min(1, (mouse.x - 6) / seekTrack.width));
                        const target = frac * root.player.length;
                        root.player.position = target;
                        root.livePosition = target;
                    }
                }
            }

            Item {
                width: parent.width
                height: 14

                Text {
                    textFormat: Text.PlainText
                    anchors.left: parent.left
                    text: root.fmtTime(root.livePosition)
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 10
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.right: parent.right
                    text: root.fmtTime(root.player ? root.player.length : 0)
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }

        // ---- transport controls -------------------------------------------
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10

            CtrlBtn {
                visible: root.player !== null && root.player.shuffleSupported
                anchors.verticalCenter: parent.verticalCenter
                glyph: "\u{f049d}"
                active: root.player !== null && root.player.shuffle
                onClicked: if (root.player)
                    root.player.shuffle = !root.player.shuffle
            }

            CtrlBtn {
                anchors.verticalCenter: parent.verticalCenter
                glyph: "\u{f04ae}"
                enabledBtn: root.player !== null && root.player.canGoPrevious
                onClicked: if (root.player)
                    root.player.previous()
            }

            CtrlBtn {
                primary: true
                anchors.verticalCenter: parent.verticalCenter
                glyph: root.player && root.player.isPlaying ? "\u{f03e4}" : "\u{f040a}"
                enabledBtn: root.player !== null && root.player.canTogglePlaying
                onClicked: if (root.player)
                    root.player.togglePlaying()
            }

            CtrlBtn {
                anchors.verticalCenter: parent.verticalCenter
                glyph: "\u{f04ad}"
                enabledBtn: root.player !== null && root.player.canGoNext
                onClicked: if (root.player)
                    root.player.next()
            }

            CtrlBtn {
                visible: root.player !== null && root.player.loopSupported
                anchors.verticalCenter: parent.verticalCenter
                glyph: root.player && root.player.loopState === MprisLoopState.Track ? "\u{f0458}" : "\u{f0456}"
                active: root.player !== null && root.player.loopState !== MprisLoopState.None
                onClicked: {
                    if (!root.player)
                        return;
                    const s = root.player.loopState;
                    root.player.loopState = s === MprisLoopState.None ? MprisLoopState.Playlist
                        : s === MprisLoopState.Playlist ? MprisLoopState.Track
                        : MprisLoopState.None;
                }
            }
        }

        // ---- active players -----------------------------------------------
        Row {
            visible: root.players.length > 1
            width: parent.width
            spacing: 6

            Repeater {
                model: root.players

                Rectangle {
                    required property var modelData
                    readonly property bool isCurrent: root.player && modelData.dbusName === root.player.dbusName
                    width: Math.min(120, pLabel.implicitWidth + 16)
                    height: 24
                    radius: 12
                    color: isCurrent ? Theme.base0D : Theme.base01

                    Text {
                        textFormat: Text.PlainText
                        id: pLabel
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, 104)
                        elide: Text.ElideRight
                        text: root.playerLabel(modelData)
                        color: isCurrent ? Theme.base00 : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                        font.bold: isCurrent
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.chosen = modelData
                    }
                }
            }
        }
    }
}
