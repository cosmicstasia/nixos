// Low-battery warnings (laptops): a notification at 15%, and a critical one
// at 5% (critical ones pop up even with do-not-disturb and stay until
// clicked). Each fires once per discharge and re-arms after charging.
import QtQuick
import Quickshell
import Quickshell.Services.UPower

Scope {
    id: root
    readonly property var dev: UPower.displayDevice
    readonly property bool present: dev !== null && dev.isLaptopBattery
    readonly property real pct: present ? (dev.percentage > 1 ? dev.percentage : dev.percentage * 100) : 100
    readonly property bool discharging: present && dev.state === UPowerDeviceState.Discharging
    property int warned: 100 // lowest threshold already announced

    function check() {
        if (!root.discharging) {
            root.warned = 100;
            return;
        }
        if (root.pct <= 5 && root.warned > 5) {
            root.warned = 5;
            Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Battery", "Battery critical", Math.round(root.pct) + "% left — plug in now"]);
        } else if (root.pct <= 15 && root.warned > 15) {
            root.warned = 15;
            Quickshell.execDetached(["notify-send", "-a", "Battery", "Battery low", Math.round(root.pct) + "% left"]);
        }
    }

    onPctChanged: check()
    onDischargingChanged: check()
}
