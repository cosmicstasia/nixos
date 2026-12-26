// Calendar popup under the clock (click the clock, or
// `qs -c main ipc call calendar toggle`). Two-pane layout: US Sunday-first
// month grid with event dots on the left, selected day's Google Calendar
// agenda and quick-add input on the right (`gcalcli`).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property date today: new Date()
    property date selectedDate: new Date()
    property int year: today.getFullYear()
    property int month: today.getMonth() // 0-11

    IpcHandler {
        target: "calendar"
        function toggle(): void {
            Ui.calendarOpen = !Ui.calendarOpen;
        }
        function refresh(): void {
            root.syncRange();
        }
    }

    function sameDay(a, b) {
        return a.getFullYear() === b.getFullYear()
            && a.getMonth() === b.getMonth()
            && a.getDate() === b.getDate();
    }

    function shiftMonth(delta) {
        const d = new Date(root.year, root.month + delta, 1);
        root.year = d.getFullYear();
        root.month = d.getMonth();
        root.syncRange();
    }

    function selectDay(d) {
        root.selectedDate = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        if (d.getFullYear() !== root.year || d.getMonth() !== root.month) {
            root.year = d.getFullYear();
            root.month = d.getMonth();
            root.syncRange();
        }
    }

    function shiftDay(delta) {
        const d = new Date(root.selectedDate.getFullYear(), root.selectedDate.getMonth(), root.selectedDate.getDate() + delta);
        root.selectDay(d);
    }

    function reset() {
        root.today = new Date();
        root.selectedDate = new Date(root.today.getFullYear(), root.today.getMonth(), root.today.getDate());
        root.year = root.today.getFullYear();
        root.month = root.today.getMonth();
        root.syncRange();
    }

    // 6 weeks x 7 days, Sunday first (US layout).
    readonly property var cells: {
        const first = new Date(root.year, root.month, 1);
        const offset = first.getDay();
        const out = [];
        for (let i = 0; i < 42; i++) {
            const d = new Date(root.year, root.month, 1 - offset + i);
            out.push({
                date: d,
                day: d.getDate(),
                inMonth: d.getMonth() === root.month,
                weekend: d.getDay() === 0 || d.getDay() === 6,
                isToday: root.sameDay(d, root.today),
                isSelected: root.sameDay(d, root.selectedDate),
                eventCount: CalendarState.eventCountForDate(d)
            });
        }
        return out;
    }

    readonly property var selectedEvents: CalendarState.eventsForDate(root.selectedDate)

    function syncRange() {
        const first = new Date(root.year, root.month, 1);
        const offset = first.getDay();
        const start = new Date(root.year, root.month, 1 - offset);
        // Exclusive end date (+1 day past the last visible cell).
        const end = new Date(root.year, root.month, 1 - offset + 43);
        CalendarState.refresh(start, end);
    }

    PanelWindow {
        id: win
        property real amount: Ui.calendarOpen ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 170
                easing.type: Easing.OutCubic
            }
        }
        visible: Ui.calendarOpen || amount > 0
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "calendar"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: if (visible) {
            root.reset();
            box.forceActiveFocus();
        }

        MouseArea {
            anchors.fill: parent
            onClicked: Ui.calendarOpen = false
        }

        Rectangle {
            id: box
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 8
            width: 632
            height: 368
            radius: 14
            color: Theme.base00
            border.width: 1
            border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38)
            opacity: win.amount
            transform: Translate {
                y: (1 - win.amount) * -12
            }
            focus: true
            Keys.onEscapePressed: Ui.calendarOpen = false
            Keys.onLeftPressed: root.shiftDay(-1)
            Keys.onRightPressed: root.shiftDay(1)
            Keys.onUpPressed: root.shiftDay(-7)
            Keys.onDownPressed: root.shiftDay(7)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Home || event.key === Qt.Key_T) {
                    root.reset();
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_BracketLeft) {
                    root.shiftMonth(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_BracketRight) {
                    root.shiftMonth(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_R) {
                    root.syncRange();
                    event.accepted = true;
                }
            }

            // Swallow clicks inside the card.
            MouseArea {
                anchors.fill: parent
            }

            Column {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                Row {
                    width: parent.width
                    height: parent.height - 26
                    spacing: 16

                    // ---- left pane: month grid ----------------------------
                    Column {
                        width: 278
                        height: parent.height
                        spacing: 10

                        // Header: ‹  December 2026  › + Today
                        Item {
                            width: parent.width
                            height: 28

                            Rectangle {
                                id: prevBtn
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 26
                                height: 26
                                radius: 5
                                color: prevArea.containsMouse ? Theme.base01 : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f0141}"
                                    color: prevArea.containsMouse ? Theme.base0D : Theme.base04
                                    font.family: Theme.font
                                    font.pixelSize: 16
                                }
                                MouseArea {
                                    id: prevArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.shiftMonth(-1)
                                }
                            }

                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: Qt.formatDate(new Date(root.year, root.month, 1), "MMMM yyyy")
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 14
                                font.bold: true
                            }

                            Rectangle {
                                id: nextBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 26
                                height: 26
                                radius: 5
                                color: nextArea.containsMouse ? Theme.base01 : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f0142}"
                                    color: nextArea.containsMouse ? Theme.base0D : Theme.base04
                                    font.family: Theme.font
                                    font.pixelSize: 16
                                }
                                MouseArea {
                                    id: nextArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.shiftMonth(1)
                                }
                            }
                        }

                        // Scrollable month grid.
                        Item {
                            width: parent.width
                            height: 236

                            MouseArea {
                                anchors.fill: parent
                                property real turned: 0
                                onWheel: wheel => {
                                    turned += wheel.angleDelta.y;
                                    if (Math.abs(turned) >= 120) {
                                        root.shiftMonth(turned > 0 ? -1 : 1);
                                        turned = 0;
                                    }
                                }
                            }

                            Grid {
                                anchors.fill: parent
                                columns: 7
                                spacing: 2

                                Repeater {
                                    model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                                    Text {
                                        textFormat: Text.PlainText
                                        required property string modelData
                                        required property int index
                                        width: 38
                                        height: 24
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData
                                        color: (index === 0 || index === 6) ? Theme.base0E : Theme.base04
                                        font.family: Theme.font
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Repeater {
                                    model: root.cells

                                    Rectangle {
                                        id: cell
                                        required property var modelData
                                        width: 38
                                        height: 33
                                        radius: 6
                                        color: modelData.isToday ? Theme.base0D
                                            : modelData.isSelected ? Theme.base01
                                            : cellArea.containsMouse ? Theme.base01
                                            : "transparent"
                                        border.width: modelData.isSelected && !modelData.isToday ? 1 : 0
                                        border.color: Theme.base0D

                                        Text {
                                            textFormat: Text.PlainText
                                            anchors.centerIn: parent
                                            anchors.verticalCenterOffset: cell.modelData.eventCount > 0 ? -3 : 0
                                            text: cell.modelData.day
                                            color: cell.modelData.isToday ? Theme.base00
                                                : !cell.modelData.inMonth ? Theme.base03
                                                : cell.modelData.weekend ? Theme.base0E
                                                : Theme.base05
                                            font.family: Theme.font
                                            font.pixelSize: 12
                                            font.bold: cell.modelData.isToday || cell.modelData.isSelected
                                        }

                                        Row {
                                            visible: cell.modelData.eventCount > 0
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: 4
                                            spacing: 2

                                            Repeater {
                                                model: Math.min(3, cell.modelData.eventCount)
                                                Rectangle {
                                                    width: 4
                                                    height: 4
                                                    radius: 2
                                                    color: cell.modelData.isToday ? Theme.base00 : Theme.base0D
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: cellArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                root.selectDay(cell.modelData.date);
                                                box.forceActiveFocus();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Today jump pill.
                        Rectangle {
                            visible: !root.sameDay(root.selectedDate, root.today) || root.year !== root.today.getFullYear() || root.month !== root.today.getMonth()
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 78
                            height: 24
                            radius: 12
                            color: todayArea.containsMouse ? Theme.base02 : Theme.base01
                            border.width: 1
                            border.color: Theme.base02

                            Text {
                                anchors.centerIn: parent
                                text: "Today"
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: todayArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.reset();
                                    box.forceActiveFocus();
                                }
                            }
                        }
                    }

                    // Divider
                    Rectangle {
                        width: 1
                        height: parent.height
                        color: Theme.base02
                    }

                    // ---- right pane: selected day agenda ------------------
                    Column {
                        width: parent.width - 278 - 1 - 32
                        height: parent.height
                        spacing: 10

                        // Selected date header + refresh button.
                        Item {
                            width: parent.width
                            height: 28

                            Column {
                                anchors.left: parent.left
                                anchors.right: refreshBtn.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0

                                Text {
                                    textFormat: Text.PlainText
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: Qt.formatDate(root.selectedDate, "dddd, MMMM d")
                                    color: Theme.base05
                                    font.family: Theme.font
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                                Text {
                                    textFormat: Text.PlainText
                                    visible: CalendarState.configured
                                    text: CalendarState.loading ? "Syncing…"
                                        : CalendarState.lastSync.length > 0 ? "Google Calendar · synced " + CalendarState.lastSync
                                        : "Google Calendar"
                                    color: Theme.base03
                                    font.family: Theme.font
                                    font.pixelSize: 10
                                }
                            }

                            Rectangle {
                                id: refreshBtn
                                visible: CalendarState.configured
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 26
                                height: 26
                                radius: 5
                                color: refreshArea.containsMouse ? Theme.base01 : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f0450}"
                                    color: CalendarState.loading ? Theme.base0D : refreshArea.containsMouse ? Theme.base0D : Theme.base04
                                    font.family: Theme.font
                                    font.pixelSize: 13
                                }
                                MouseArea {
                                    id: refreshArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        root.syncRange();
                                        box.forceActiveFocus();
                                    }
                                }
                            }
                        }

                        // Error / status line.
                        Text {
                            textFormat: Text.PlainText
                            visible: CalendarState.error.length > 0 || CalendarState.actionStatus.length > 0
                            width: parent.width
                            elide: Text.ElideRight
                            text: CalendarState.error.length > 0 ? CalendarState.error : CalendarState.actionStatus
                            color: CalendarState.error.length > 0 ? Theme.base08 : Theme.base0B
                            font.family: Theme.font
                            font.pixelSize: 11
                        }

                        // Not connected state.
                        Item {
                            visible: !CalendarState.configured
                            width: parent.width
                            height: parent.height - 46

                            Column {
                                anchors.centerIn: parent
                                width: parent.width - 16
                                spacing: 10

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "\u{f00ed}"
                                    color: Theme.base0D
                                    font.family: Theme.font
                                    font.pixelSize: 28
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "Connect Google Calendar"
                                    color: Theme.base05
                                    font.family: Theme.font
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    text: "Sign in once with gcalcli to show events, dots on the grid, and quick-add."
                                    color: Theme.base04
                                    font.family: Theme.font
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 140
                                    height: 30
                                    radius: 6
                                    color: connectArea.containsMouse ? Qt.lighter(Theme.base0D, 1.08) : Theme.base0D

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Run gcalcli init"
                                        color: Theme.base00
                                        font.family: Theme.font
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                    MouseArea {
                                        id: connectArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            Ui.calendarOpen = false;
                                            CalendarState.connectGoogleCalendar();
                                        }
                                    }
                                }
                            }
                        }

                        // Connected: empty state.
                        Item {
                            visible: CalendarState.configured && root.selectedEvents.length === 0
                            width: parent.width
                            height: parent.height - 86 - (CalendarState.error.length > 0 || CalendarState.actionStatus.length > 0 ? 22 : 0)

                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: CalendarState.loading ? "Syncing…" : "No events scheduled"
                                color: Theme.base03
                                font.family: Theme.font
                                font.pixelSize: 12
                            }
                        }

                        // Connected: scrollable agenda list.
                        ListView {
                            visible: CalendarState.configured && root.selectedEvents.length > 0
                            width: parent.width
                            height: parent.height - 86 - (CalendarState.error.length > 0 || CalendarState.actionStatus.length > 0 ? 22 : 0)
                            clip: true
                            spacing: 6
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.selectedEvents

                            delegate: Rectangle {
                                id: evRow
                                required property var modelData
                                readonly property string link: modelData.joinUrl || modelData.url || ""

                                width: ListView.view.width
                                height: evCol.implicitHeight + 14
                                radius: 7
                                color: Theme.base01

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 6
                                    width: 3
                                    radius: 2
                                    color: evRow.modelData.allDay ? Theme.base0E : Theme.base0D
                                }

                                Column {
                                    id: evCol
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.right: joinBtn.visible ? joinBtn.left : parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    Text {
                                        textFormat: Text.PlainText
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: evRow.modelData.title
                                        color: Theme.base05
                                        font.family: Theme.font
                                        font.pixelSize: 12
                                        font.bold: true
                                    }
                                    Text {
                                        textFormat: Text.PlainText
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: {
                                            const parts = [CalendarState.eventTimeLabel(evRow.modelData)];
                                            if (evRow.modelData.calendar)
                                                parts.push(evRow.modelData.calendar);
                                            return parts.join(" · ");
                                        }
                                        color: Theme.base04
                                        font.family: Theme.font
                                        font.pixelSize: 10
                                    }
                                    Text {
                                        textFormat: Text.PlainText
                                        visible: evRow.modelData.location.length > 0
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: evRow.modelData.location
                                        color: Theme.base03
                                        font.family: Theme.font
                                        font.pixelSize: 10
                                    }
                                }

                                Rectangle {
                                    id: joinBtn
                                    visible: evRow.link.length > 0
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 44
                                    height: 22
                                    radius: 4
                                    color: joinArea.containsMouse ? Theme.base0D : Theme.base02

                                    Text {
                                        textFormat: Text.PlainText
                                        anchors.centerIn: parent
                                        text: evRow.modelData.joinUrl ? "Join" : "Open"
                                        color: joinArea.containsMouse ? Theme.base00 : Theme.base05
                                        font.family: Theme.font
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                    MouseArea {
                                        id: joinArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: AppLaunch.run(["xdg-open", evRow.link])
                                    }
                                }
                            }
                        }

                        // Quick add input.
                        Rectangle {
                            visible: CalendarState.configured
                            width: parent.width
                            height: 32
                            radius: 6
                            color: Theme.base01
                            border.width: quickInput.activeFocus ? 1 : 0
                            border.color: Theme.base0D

                            TextInput {
                                id: quickInput
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.base05
                                selectionColor: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.35)
                                selectedTextColor: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                                enabled: !CalendarState.adding
                                onAccepted: {
                                    if (text.trim().length > 0)
                                        CalendarState.quickAdd(text);
                                    else
                                        box.forceActiveFocus();
                                }
                                // Keep the text until it is really in the calendar.
                                Connections {
                                    target: CalendarState
                                    function onAdded() {
                                        quickInput.text = "";
                                        box.forceActiveFocus();
                                    }
                                }
                                Keys.onEscapePressed: {
                                    text = "";
                                    box.forceActiveFocus();
                                }
                            }

                            Text {
                                visible: quickInput.text.length === 0
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Quick add (e.g. Lunch Friday 12pm)…"
                                color: Theme.base03
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                        }
                    }
                }

                // Footer keyboard hint.
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "←→↑↓ Day · [ ] Month · t Today · r Refresh · Esc Close"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }
    }
}
