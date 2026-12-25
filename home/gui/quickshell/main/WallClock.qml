// Wall-clock timer that always arms the next tick from the epoch clock. Using
// epoch milliseconds (rather than local wall time) keeps the delay positive
// across DST fall-back and lets resync() catch up after suspend/NTP steps.
import QtQuick

Timer {
    id: root

    property int step: 60000
    property date date: new Date()

    function arm() {
        var now = Date.now();
        interval = Math.max(1, root.step - (now % root.step));
        restart();
    }

    // Re-read the wall clock now and re-arm the next whole-step tick.
    function resync() {
        root.date = new Date();
        root.arm();
    }

    onStepChanged: root.arm()
    onTriggered: {
        root.date = new Date();
        root.arm();
    }
    Component.onCompleted: root.arm()
}
