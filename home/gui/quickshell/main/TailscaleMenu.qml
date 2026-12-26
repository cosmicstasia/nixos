// Tailscale popup: connection state and toggle, this machine's address,
// searchable machine list with copy actions, and exit-node selection.
// Opens from the bar's Tailscale indicator; right-click that indicator to
// toggle the daemon connection directly.
import QtQuick
import Quickshell
import Quickshell.Io

DetailPanel {
    id: root

    detailName: "tailscale"
    panelWidth: 430

    property string query: ""

    readonly property var filteredPeers: {
        const q = root.query.trim().toLowerCase();
        if (q.length === 0)
            return TailscaleState.peers;
        return TailscaleState.peers.filter(p =>
            (p.hostName + " " + p.dnsName + " " + p.ip).toLowerCase().indexOf(q) !== -1);
    }

    Row {
        width: parent.width
        spacing: 10

        TailscaleIcon {
            anchors.verticalCenter: parent.verticalCenter
            iconSize: 22
            color: TailscaleState.isActive ? Theme.base05 : Theme.base03
            crossed: !TailscaleState.isActive
            warning: TailscaleState.needsLogin
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            // Icon (22) + refresh (26) + toggle (42) + three 10px gaps.
            width: parent.width - 120
            spacing: 1

            Text {
                text: "Tailscale"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                textFormat: Text.PlainText
                text: TailscaleState.statusText
                color: TailscaleState.isActive ? Theme.base0B
                    : TailscaleState.needsLogin ? Theme.base0A : Theme.base03
                font.family: Theme.font
                font.pixelSize: 12
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 26
            radius: 13
            color: refreshArea.containsMouse ? Theme.base02 : Theme.base01

            Text {
                anchors.centerIn: parent
                text: "\u{f021}"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 13
            }
            MouseArea {
                id: refreshArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: TailscaleState.refresh(true)
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 42
            height: 22
            radius: 11
            color: TailscaleState.isActive ? Theme.base0D : Theme.base02
            Behavior on color { ColorAnimation { duration: 160 } }

            Rectangle {
                x: TailscaleState.isActive ? 22 : 2
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: Theme.base05
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: TailscaleState.toggle()
            }
        }
    }

    Text {
        textFormat: Text.PlainText
        visible: TailscaleState.actionStatus.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: TailscaleState.actionStatus
        color: Theme.base0D
        font.family: Theme.font
        font.pixelSize: 12
    }

    Text {
        textFormat: Text.PlainText
        visible: TailscaleState.notice.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: TailscaleState.notice
        color: Theme.base0B
        font.family: Theme.font
        font.pixelSize: 12
    }

    Text {
        textFormat: Text.PlainText
        visible: text.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: TailscaleState.actionError || TailscaleState.lastError
        color: Theme.base08
        font.family: Theme.font
        font.pixelSize: 11
    }

    Rectangle {
        visible: TailscaleState.actionError.indexOf("Access denied") !== -1
        width: 150
        height: 28
        radius: 5
        color: authArea.containsMouse ? Theme.base02 : Theme.base01
        border.width: 1
        border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.6)

        Text {
            anchors.centerIn: parent
            text: "Authorize this user"
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 11
        }
        MouseArea {
            id: authArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: TailscaleState.authorizeOperator()
        }
    }

    // This machine's address.
    Rectangle {
        visible: TailscaleState.isActive && TailscaleState.selfIp.length > 0
        width: parent.width
        height: selfColumn.implicitHeight + 20
        radius: 6
        color: Theme.base01

        Column {
            id: selfColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 4

            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                text: TailscaleState.selfName + (TailscaleState.tailnetName.length > 0 ? "  ·  " + TailscaleState.tailnetName : "")
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
                font.bold: true
            }
            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                text: TailscaleState.selfIp
                color: Theme.base0D
                font.family: Theme.font
                font.pixelSize: 12
                MouseArea {
                    anchors.fill: parent
                    onClicked: TailscaleState.copyText(TailscaleState.selfIp)
                }
            }
            Text {
                textFormat: Text.PlainText
                width: parent.width
                elide: Text.ElideRight
                text: TailscaleState.selfDnsName
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
                MouseArea {
                    anchors.fill: parent
                    onClicked: TailscaleState.copyText(TailscaleState.selfDnsName)
                }
            }
            Text {
                text: "Click the IP or DNS name to copy"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
    }

    Text {
        visible: !TailscaleState.isActive && !TailscaleState.actionBusy
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Right-click the bar icon to toggle Tailscale."
        color: Theme.base04
        font.family: Theme.font
        font.pixelSize: 11
    }

    // Machine search.
    Rectangle {
        visible: TailscaleState.isActive && TailscaleState.peers.length > 0
        width: parent.width
        height: 32
        radius: 6
        color: Theme.base01
        border.width: 1
        border.color: searchInput.activeFocus ? Theme.base0D : Theme.base02

        TextInput {
            id: searchInput
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.base05
            selectionColor: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.35)
            selectedTextColor: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
            onTextChanged: root.query = text
            Keys.onEscapePressed: event => {
                if (text.length > 0)
                    text = "";
                else
                    event.accepted = false;
            }
            Connections {
                target: root
                function onOpenedChanged() {
                    if (!root.opened)
                        searchInput.text = "";
                }
            }
        }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: searchInput.text.length === 0
            text: "Search machines…"
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 12
        }
    }

    ListView {
        visible: TailscaleState.isActive && root.filteredPeers.length > 0
        width: parent.width
        height: Math.min(contentHeight, 280)
        clip: true
        spacing: 2
        model: root.filteredPeers
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: row
            required property var modelData
            width: ListView.view.width
            height: 38
            radius: 5
            color: rowArea.containsMouse ? Theme.base01 : "transparent"

            Text {
                textFormat: Text.PlainText
                id: osIcon
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 16
                horizontalAlignment: Text.AlignHCenter
                text: TailscaleState.osGlyph(row.modelData.os)
                color: row.modelData.online ? Theme.base05 : Theme.base03
                font.family: Theme.font
                font.pixelSize: 14
            }

            Column {
                anchors.left: osIcon.right
                anchors.leftMargin: 8
                anchors.right: onlineDot.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.modelData.hostName
                    color: row.modelData.online ? Theme.base05 : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                    font.bold: row.modelData.online
                }
                Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    elide: Text.ElideRight
                    text: (row.modelData.ip || "—") + (row.modelData.online ? "" : "  ·  offline")
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }

            Rectangle {
                id: onlineDot
                visible: row.modelData.online
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: Theme.base0B
            }

            MouseArea {
                id: rowArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton)
                        TailscaleState.copyText(row.modelData.dnsName || row.modelData.hostName);
                    else
                        TailscaleState.copyText(row.modelData.ip || row.modelData.dnsName || row.modelData.hostName);
                }
            }
        }
    }

    Text {
        textFormat: Text.PlainText
        visible: TailscaleState.isActive && root.filteredPeers.length === 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.query.length > 0 ? "No matching machines" : "No machines in this tailnet"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 11
    }

    Text {
        visible: TailscaleState.isActive && root.filteredPeers.length > 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Click a machine to copy its IP · right-click for DNS"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 10
    }

    // Exit nodes.
    Text {
        visible: TailscaleState.isActive && TailscaleState.exitNodes.length > 0
        text: "Exit nodes"
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 12
        font.bold: true
    }

    Repeater {
        model: TailscaleState.isActive ? TailscaleState.exitNodes : []

        Rectangle {
            id: exitRow
            required property var modelData
            width: parent.width
            height: 32
            radius: 5
            color: exitArea.containsMouse ? Theme.base01 : "transparent"

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u{f0e7}"
                    color: exitRow.modelData.exitNode ? Theme.base0D : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 13
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 80
                    elide: Text.ElideRight
                    text: exitRow.modelData.hostName
                    color: exitRow.modelData.exitNode ? Theme.base0D : Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 12
                    font.bold: exitRow.modelData.exitNode
                }
                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: exitRow.modelData.exitNode ? "Active" : "Use"
                    color: exitRow.modelData.exitNode ? Theme.base0B : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }

            MouseArea {
                id: exitArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: TailscaleState.setExitNode(exitRow.modelData)
            }
        }
    }
}
