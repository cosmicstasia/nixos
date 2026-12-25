// Rectangle-compatible surface with padding and border-content insets.
import QtQuick

Rectangle {
    id: root

    property real padding: 0
    property real topPadding: padding
    property real rightPadding: padding
    property real bottomPadding: padding
    property real leftPadding: padding

    readonly property real borderTop: border.width
    readonly property real borderRight: border.width
    readonly property real borderBottom: border.width
    readonly property real borderLeft: border.width
    readonly property real contentTopInset: borderTop + topPadding
    readonly property real contentRightInset: borderRight + rightPadding
    readonly property real contentBottomInset: borderBottom + bottomPadding
    readonly property real contentLeftInset: borderLeft + leftPadding

    border.width: 1
}
