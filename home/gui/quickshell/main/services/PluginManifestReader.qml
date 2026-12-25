// One manifest read for PluginRegistry. A FileView wrapped as a QtObject so
// the registry can create readers dynamically for whatever the directory scan
// found, without a Repeater or a hardcoded plugin list.
import QtQuick
import Quickshell.Io

QtObject {
    id: root

    property string relativePath: ""
    property string baseDir: ""

    signal manifestLoaded(string path, string raw)
    signal manifestFailed(string path)

    property FileView view: FileView {
        id: view
        path: root.baseDir + "/" + root.relativePath
        printErrors: false
        blockLoading: false
        onLoaded: root.manifestLoaded(root.relativePath, view.text())
        onLoadFailed: root.manifestFailed(root.relativePath)
    }
}
