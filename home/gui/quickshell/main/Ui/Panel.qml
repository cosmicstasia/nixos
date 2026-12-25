// Base item for plugin-supplied panels/overlays. A plugin entry point extends
// this (or exposes the same open/close/opened contract) and puts its UI inside
// an OverlayWindow/PopupCard or directly in an item. PluginHost injects
// pluginId, pluginHost, manifest and payload when the Loader creates it.
import QtQuick

Item {
    id: root

    property string pluginId: ""
    property var pluginHost: null
    property var manifest: null
    property var payload: ""
    property var settings: ({})
    property alias controller: panelController
    readonly property bool opened: panelController.open
    default property alias content: contentHolder.data

    signal closed()

    function open(payloadValue) {
        if (payloadValue !== undefined && payloadValue !== null)
            root.payload = payloadValue;
        panelController.show();
    }

    function close() {
        panelController.hide();
    }

    function toggle() {
        if (panelController.open)
            close();
        else
            open();
    }

    function setting(name, fallback) {
        var value = root.settings ? root.settings[name] : undefined;
        return value === undefined || value === null ? fallback : value;
    }

    PanelController {
        id: panelController
        onOpenChanged: {
            if (!open)
                root.closed();
        }
    }

    Item {
        id: contentHolder
        anchors.fill: parent
    }
}
