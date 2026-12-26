// One city row in the world-clock panel: name, local date, daylight strip,
// time and offset, with reorder and remove controls.
import QtQuick
import "../.."

Rectangle {
    id: row

    property var panel: null
    property var city: ({})
    property var rowData: ({})
    required property int index
    property int count: 0
    property bool selected: false
    property string offsetMode: "home"

    signal selectRequested()
    signal removeRequested()
    signal moveUpRequested()
    signal moveDownRequested()

    readonly property bool ready: rowData && rowData.ready === true
    readonly property bool hovered: rowHover.hovered
    readonly property string offsetText: {
        if (!row.ready) return "";
        return row.offsetMode === "utc" ? (rowData.utcOffset || "") : (rowData.relative || "");
    }

    width: parent ? parent.width : 0
    height: 66
    radius: 7
    color: row.selected ? Theme.base02
        : row.hovered ? Theme.base01 : Theme.base01
    border.width: row.selected ? 1 : 0
    border.color: Theme.base0D

    HoverHandler { id: rowHover }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onClicked: row.selectRequested()
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.right: timeColumn.left
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Row {
            width: parent.width
            spacing: 8

            Text {
                textFormat: Text.PlainText
                elide: Text.ElideRight
                width: Math.min(implicitWidth, parent.width - dateText.implicitWidth - 10)
                text: row.city.name || (row.rowData && row.rowData.label) || ""
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 13
                font.bold: true
            }
            Text {
                textFormat: Text.PlainText
                id: dateText
                text: row.ready
                    ? row.rowData.date + (row.rowData.dayLabel.length > 0 ? " · " + row.rowData.dayLabel : "")
                    : "…"
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 10
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        DaylightStrip {
            width: parent.width
            ready: row.ready
            offsetMinutes: row.ready ? row.rowData.offsetMinutes : 0
            progress: row.ready ? row.rowData.progress : 0
            lat: row.ready && row.rowData.lat !== null ? row.rowData.lat : 0
            lon: row.ready && row.rowData.lon !== null ? row.rowData.lon : 0
            hasPlace: row.ready && row.rowData.lat !== null && row.rowData.lon !== null
            nowMs: row.panel ? row.panel.nowMs : Date.now()
        }
    }

    Column {
        id: timeColumn
        // Fixed, so the strips line up from row to row.
        width: 112
        anchors.right: controls.left
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Item {
            anchors.right: parent.right
            width: timeText.width + (meridiemText.visible ? meridiemText.width + 5 : 0)
            height: timeText.height

            Text {
                id: timeText
                textFormat: Text.PlainText
                text: row.ready ? row.rowData.time : "—"
                color: row.ready ? Theme.base05 : Theme.base03
                font.family: Theme.font
                font.pixelSize: 24
                font.bold: true
            }
            Text {
                id: meridiemText
                textFormat: Text.PlainText
                anchors.left: timeText.right
                anchors.leftMargin: 5
                anchors.baseline: timeText.baseline
                visible: row.ready && row.rowData.meridiem.length > 0
                text: row.ready ? row.rowData.meridiem : ""
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 11
            }
        }
        Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            text: row.offsetText
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }
    }

    Row {
        id: controls
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3
        opacity: row.hovered || row.selected ? 1 : 0.55
        Behavior on opacity { NumberAnimation { duration: 120 } }

        component RowButton: Rectangle {
            id: btn
            property string glyph: ""
            property bool active: true
            signal clicked()
            width: 22
            height: 22
            radius: 4
            color: area.containsMouse && btn.active ? Theme.base02 : "transparent"
            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: btn.glyph
                color: btn.active ? Theme.base05 : Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                enabled: btn.active
                onClicked: btn.clicked()
            }
        }

        RowButton {
            glyph: "↑"
            active: row.index > 0
            onClicked: row.moveUpRequested()
        }
        RowButton {
            glyph: "↓"
            active: row.index < row.count - 1
            onClicked: row.moveDownRequested()
        }
        RowButton {
            glyph: "✕"
            active: row.count > 1
            onClicked: row.removeRequested()
        }
    }
}
