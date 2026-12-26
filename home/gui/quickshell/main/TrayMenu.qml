// Themed right-click menu for system tray icons, rendered from the item's
// DBusMenu tree with the shell's own Theme colours and anchored below the
// clicked icon. Supports submenus, checkboxes/radios, separators, disabled
// entries and scrolling.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.DBusMenu

PanelWindow {
    id: root

    visible: Ui.trayMenuOpen
    screen: Ui.trayScreen
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "tray-menu"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    property var submenuOpeners: []
    property var submenuTitles: []
    readonly property bool inSubmenu: submenuOpeners.length > 0
    readonly property var activeChildren: inSubmenu ? submenuOpeners[submenuOpeners.length - 1].children : topOpener.children
    readonly property int maxChars: {
        const values = activeChildren && activeChildren.values ? activeChildren.values : [];
        let maxLen = 12;
        for (let i = 0; i < values.length; i++) {
            if (!values[i].isSeparator)
                maxLen = Math.max(maxLen, String(values[i].text || "").length);
        }
        return maxLen;
    }
    readonly property real menuWidth: Math.min(380, Math.max(220, maxChars * 7.6 + 68))
    readonly property real menuHeight: menuColumn.implicitHeight

    function resetMenu() {
        const openers = submenuOpeners;
        submenuOpeners = [];
        submenuTitles = [];
        for (let i = openers.length - 1; i >= 0; i--)
            openers[i].destroy();
    }

    function openSubmenu(entry) {
        const opener = submenuOpenerComponent.createObject(root, {
            menu: entry
        });
        if (!opener)
            return;
        const openers = submenuOpeners.slice();
        openers.push(opener);
        submenuOpeners = openers;
        const titles = submenuTitles.slice();
        titles.push(entry.text || "Back");
        submenuTitles = titles;
    }

    function back() {
        if (submenuOpeners.length === 0)
            return;
        const openers = submenuOpeners.slice();
        const top = openers.pop();
        submenuOpeners = openers;
        const titles = submenuTitles.slice();
        titles.pop();
        submenuTitles = titles;
        top.destroy();
    }

    onVisibleChanged: {
        root.resetMenu();
        if (visible)
            keyCatcher.forceActiveFocus();
    }

    Component {
        id: submenuOpenerComponent
        QsMenuOpener {}
    }

    QsMenuOpener {
        id: topOpener
        menu: Ui.trayItem ? Ui.trayItem.menu : null
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: Ui.closeTrayMenu()
    }

    Rectangle {
        id: card
        x: Math.max(10, Math.min(Ui.trayAnchorX - width, root.width - width - 10))
        y: Math.max(10, Math.min(Ui.trayAnchorY, root.height - height - 10))
        width: root.menuWidth
        height: Math.min(root.menuHeight + 12, root.height - 20)
        radius: 8
        color: Theme.base00
        border.width: 2
        border.color: Theme.base0D

        MouseArea {
            anchors.fill: parent
        }

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: 6
            contentWidth: width
            contentHeight: root.menuHeight
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: menuColumn
                width: flick.width
                spacing: 1

                Rectangle {
                    visible: root.inSubmenu
                    width: parent.width
                    height: visible ? 28 : 0
                    radius: 4
                    color: backArea.containsMouse ? Theme.base01 : "transparent"

                    Item {
                        anchors.fill: parent

                        Text {
                            id: backGlyph
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u{f053}"
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.left: backGlyph.right
                            anchors.leftMargin: 8
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: root.submenuTitles.length > 0 ? root.submenuTitles[root.submenuTitles.length - 1] : "Back"
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 12
                            font.bold: true
                        }
                    }
                    MouseArea {
                        id: backArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.back()
                    }
                }

                Repeater {
                    model: root.activeChildren

                    Rectangle {
                        id: row
                        required property var modelData
                        readonly property bool sep: modelData.isSeparator
                        readonly property bool checkable: modelData.buttonType === QsMenuButtonType.CheckBox
                            || modelData.buttonType === QsMenuButtonType.RadioButton
                        readonly property bool checked: modelData.checkState === Qt.Checked

                        width: menuColumn.width
                        height: sep ? 9 : 30
                        radius: 4
                        color: !sep && rowArea.containsMouse && modelData.enabled ? Theme.base01 : "transparent"

                        Rectangle {
                            visible: row.sep
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            height: 1
                            color: Theme.base02
                        }

                        Item {
                            visible: !row.sep
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8

                            Item {
                                id: iconSlot
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16

                                Rectangle {
                                    visible: row.checkable
                                    anchors.centerIn: parent
                                    width: 13
                                    height: 13
                                    radius: 3
                                    color: "transparent"
                                    border.width: 1
                                    border.color: row.modelData.enabled ? Theme.base0D : Theme.base03

                                    Rectangle {
                                        visible: row.checked
                                        anchors.centerIn: parent
                                        width: 7
                                        height: 7
                                        radius: 2
                                        color: Theme.base0D
                                    }
                                }

                                Image {
                                    visible: !row.checkable && row.modelData.icon !== ""
                                    anchors.fill: parent
                                    sourceSize.width: 16
                                    sourceSize.height: 16
                                    smooth: true
                                    source: row.modelData.icon || ""
                                }
                            }

                            Text {
                                textFormat: Text.PlainText
                                id: entryLabel
                                anchors.left: iconSlot.right
                                anchors.leftMargin: 8
                                anchors.right: submenuGlyph.left
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: row.modelData.text
                                color: row.modelData.enabled ? Theme.base05 : Theme.base03
                                font.family: Theme.font
                                font.pixelSize: 12
                            }

                            Text {
                                id: submenuGlyph
                                visible: row.modelData.hasChildren
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u{f054}"
                                color: row.modelData.enabled ? Theme.base04 : Theme.base03
                                font.family: Theme.font
                                font.pixelSize: 10
                            }
                        }

                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !row.sep && row.modelData.enabled
                            onClicked: {
                                if (row.modelData.hasChildren) {
                                    root.openSubmenu(row.modelData);
                                } else {
                                    row.modelData.triggered();
                                    Ui.closeTrayMenu();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (root.inSubmenu)
                root.back();
            else
                Ui.closeTrayMenu();
        }
        Keys.onLeftPressed: {
            if (root.inSubmenu)
                root.back();
        }
    }
}
