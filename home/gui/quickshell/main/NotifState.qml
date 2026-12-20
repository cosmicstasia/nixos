// Shared notification state: history (newest first, last 50), unread count,
// do-not-disturb, and whether the centre is open. Written by
// Notifications.qml, read by the bar's bell and NotificationCenter.qml.
pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: state

    property bool dnd: false
    property bool centerOpen: false
    property int unread: 0
    property ListModel history: ListModel {}

    function add(n) {
        history.insert(0, {
            appName: n.appName || "",
            summary: n.summary || "",
            body: n.body || "",
            critical: n.urgency === 2,
            time: Qt.formatTime(new Date(), "HH:mm")
        });
        if (history.count > 50)
            history.remove(50, history.count - 50);
        if (!centerOpen)
            unread++;
    }

    function clear() {
        history.clear();
        unread = 0;
    }

    onCenterOpenChanged: if (centerOpen)
        unread = 0
}
