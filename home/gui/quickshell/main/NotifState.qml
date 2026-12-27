// Shared notification state: do-not-disturb, unread count, the history shown
// in the notification centre panel, and whether that panel is open. The deck
// daemon (Notifications.qml) owns the real state and mirrors it here for the
// bar, QuickSettings, launcher and NotificationCenter.
pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: state

    property bool dnd: false
    property bool centerOpen: false
    property int unread: 0
    // The unread cards as { app, icon }, for the dock's badges.
    property var unreadCards: []
    property ListModel history: ListModel {}
    property var service: null

    function clear() {
        if (service) {
            service.clearHistory();
        } else {
            history.clear();
            unread = 0;
        }
    }

    function removeHistory(index) {
        if (service) {
            service.removeHistoryAt(index);
        } else {
            history.remove(index);
        }
    }

    onCenterOpenChanged: if (centerOpen) {
        unread = 0;
        Ui.closePopups("center");
    }
}
