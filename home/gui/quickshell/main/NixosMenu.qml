// NixOS logo menu at the far left of the bar: a quick launcher and system
// action menu that opens under the logo.
import QtQuick
import Quickshell

DetailPanel {
    id: root

    detailName: "nixos"
    panelWidth: 300
    alignLeft: true

    function run(cmd) {
        Ui.detail = "";
        Quickshell.execDetached(cmd);
    }

    component MenuRow: Rectangle {
        id: row
        property string icon
        property string label
        property string hint: ""
        signal clicked
        width: parent.width
        height: 32
        radius: 5
        color: rowArea.containsMouse ? Theme.base01 : "transparent"

        Text {
            id: rowIcon
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            horizontalAlignment: Text.AlignHCenter
            text: row.icon
            color: Theme.base0D
            font.family: Theme.font
            font.pixelSize: 14
        }
        Text {
            anchors.left: rowIcon.right
            anchors.leftMargin: 8
            anchors.right: rowHint.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: row.label
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
        }
        Text {
            id: rowHint
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: row.hint
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 10
        }
        MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.clicked()
        }
    }

    component Divider: Rectangle {
        width: parent.width
        height: 1
        color: Theme.base02
    }

    Row {
        width: parent.width
        spacing: 10

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{f313}"
            color: Theme.base0D
            font.family: Theme.font
            font.pixelSize: 24
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            Text {
                text: "NixOS"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                text: "System menu"
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }
        }
    }

    Column {
        width: parent.width
        spacing: 2

        MenuRow {
            icon: "\u{f002}"
            label: "App launcher"
            hint: "Space"
            onClicked: root.run(["qs", "-c", "main", "ipc", "call", "launcher", "toggle"])
        }
        MenuRow {
            icon: "\u{f120}"
            label: "Terminal"
            hint: "Return"
            onClicked: root.run(["ghostty"])
        }
        MenuRow {
            icon: "\u{f07b}"
            label: "Files"
            onClicked: root.run(["strata"])
        }
    }

    Divider {}

    Column {
        width: parent.width
        spacing: 2

        MenuRow {
            icon: "\u{f013}"
            label: "Quick settings"
            hint: "Super+C"
            onClicked: root.run(["qs", "-c", "main", "ipc", "call", "quicksettings", "toggle"])
        }
        MenuRow {
            icon: "\u{f043}"
            label: "Theme picker"
            hint: "Super+Ctrl+T"
            onClicked: root.run(["qs", "-c", "main", "ipc", "call", "launcher", "themes"])
        }
        MenuRow {
            icon: "\u{f03e}"
            label: "Next wallpaper"
            onClicked: root.run(["theme", "--next-wallpaper"])
        }
        MenuRow {
            icon: "\u{f009a}"
            label: "Notifications"
            hint: "Super+N"
            onClicked: root.run(["qs", "-c", "main", "ipc", "call", "notifications", "center"])
        }
        MenuRow {
            icon: "\u{f0104}"
            label: "Screenshot"
            hint: "Print"
            onClicked: root.run(["screenshot", "edit"])
        }
        MenuRow {
            icon: "\u{f130}"
            label: "Screen + Mic"
            onClicked: root.run(["screenrec", "--with-desktop-audio", "--with-microphone-audio"])
        }
        MenuRow {
            icon: "\u{f03d}"
            label: "Screen + Webcam"
            onClicked: root.run(["screenrec", "--with-desktop-audio", "--with-microphone-audio", "--with-webcam"])
        }
        MenuRow {
            icon: "\u{f04d}"
            label: "Stop Recording"
            onClicked: root.run(["screenrec", "--stop-recording"])
        }
        MenuRow {
            icon: "\u{f313}"
            label: "Rebuild NixOS"
            hint: "update"
            onClicked: root.run([
                "ghostty",
                "-e",
                "bash",
                "-lc",
                "nh os switch /home/anastasia/nixos"
            ])
        }
    }

    Divider {}

    Column {
        width: parent.width
        spacing: 2

        MenuRow {
            icon: "\u{f033e}"
            label: "Lock screen"
            hint: "Super+Esc"
            onClicked: root.run(["lock-screen"])
        }
        MenuRow {
            icon: "\u{f0425}"
            label: "Power menu"
            hint: "Super+Shift+Esc"
            onClicked: root.run(["qs", "-c", "main", "ipc", "call", "power", "toggle"])
        }
    }
}
