// Open/closed state for a plugin panel or overlay. Kept separate from the
// panel content so lazy loaders, IPC and popup switching can share it.
import QtQuick

QtObject {
    id: root

    property bool open: false

    function show() {
        if (!root.open)
            root.open = true;
    }

    function hide() {
        if (root.open)
            root.open = false;
    }

    function toggle() {
        root.open = !root.open;
    }
}
