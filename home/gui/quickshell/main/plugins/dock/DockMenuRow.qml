import QtQuick

// One row of a small popup menu: a label, a checkmark when `checked`, and
// `triggered()` on click. The menu owning it closes itself in its handler.
Rectangle {
    id: row

    property string text: ""
    property bool checked: false
    property bool danger: false
    property bool highlighted: false
    property bool submenu: false
    property bool submenuBefore: false
    readonly property bool hovered: rowMouse.containsMouse
    readonly property real contentWidth: label.implicitWidth + DockStyle.spacing.controlPaddingX * 3 + DockStyle.font.body
    signal triggered()

    width: parent ? parent.width : 0
    height: visible ? DockStyle.spacing.popupRowHeight : 0
    radius: DockStyle.surfaceRadius - DockStyle.spacing.sm
    color: rowMouse.containsMouse || highlighted ? DockStyle.hoverFill : "transparent"

    Text {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: DockStyle.spacing.controlPaddingX
        textFormat: Text.PlainText
        width: Math.min(implicitWidth, row.width - DockStyle.spacing.controlPaddingX * 2 - (row.checked || row.submenu ? DockStyle.space(18) : 0))
        elide: Text.ElideRight
        text: row.text
        color: row.danger ? DockColors.urgent : DockColors.popups.text
        font.family: DockStyle.font.family
        font.pixelSize: DockStyle.font.body
    }

    Text {
        visible: row.checked || row.submenu
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: DockStyle.spacing.controlPaddingX
        textFormat: Text.PlainText
        text: row.submenu ? (row.submenuBefore ? "‹" : "›") : "✓"
        color: row.submenu ? DockColors.popups.text : DockColors.accent
        font.family: DockStyle.font.family
        font.pixelSize: DockStyle.font.body
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.triggered()
    }
}
