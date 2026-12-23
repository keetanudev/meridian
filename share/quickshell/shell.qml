import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "."
import "bar"
import "lock"
import "notify"
import "osd"
import "wifi"
import "bt"
import "power"
import "pickers"
import QtQuick

ShellRoot {
    id: shellRoot

    // Set by the IPC handler below when engage is requested before
    // the lock Loader has activated.
    property bool lockPending: false

    // Phase 2: notification server enabled unless MER_NO_NOTIFY=1
    // (tests/rollback switch, see docs/phase2.md).
    readonly property bool notifyEnabled: Quickshell.env("MER_NO_NOTIFY") !== "1"

    // Phase 3: OSD watcher enabled unless MER_NO_OSD=1. The
    // watcher (Osd) is created at startup; its surface stays lazy
    // until the first volume event (see osd/Osd.qml).
    readonly property bool osdEnabled: Quickshell.env("MER_NO_OSD") !== "1"

    // Phase 4a: Wi-Fi watcher eager (bar state), panel lazy.
    // MER_NO_WIFI_PANEL=1 disables both for tests/rollback.
    readonly property bool wifiEnabledModule: Quickshell.env("MER_NO_WIFI_PANEL") !== "1"

    // Phase 4b: Bluetooth watcher/panel unless MER_NO_BT_PANEL=1.
    readonly property bool btEnabledModule: Quickshell.env("MER_NO_BT_PANEL") !== "1"

    // Phase 4c: Power watcher/panel unless MER_NO_POWER_PANEL=1.
    readonly property bool powerEnabledModule: Quickshell.env("MER_NO_POWER_PANEL") !== "1"

    // Only one dropdown may be open at a time: opening one closes the
    // others (clicking the same icon still toggles it shut).
    function closeOtherPanels(keep) {
        if (keep !== "wifi" && wifiLoader.item)
            wifiLoader.item.hidePanel();
        if (keep !== "bt" && btLoader.item)
            btLoader.item.hidePanel();
        if (keep !== "power" && powerLoader.item)
            powerLoader.item.hidePanel();
        if (keep !== "picker" && pickerLoader.item)
            pickerLoader.item.cancelAndClose();
    }

    // Picker is one lazy surface; the first IPC open activates it.
    property string pendingPickerMode: ""

    function openPicker(mode) {
        closeOtherPanels("picker");
        if (!pickerLoader.active) {
            pendingPickerMode = mode;
            pickerLoader.active = true;
        } else if (pickerLoader.item) {
            pickerLoader.item.openMode(mode);
        }
    }

    function closePicker() {
        if (pickerLoader.item)
            pickerLoader.item.cancelAndClose();
    }

    PanelWindow {
        id: barWindow
        anchors.top: true
        anchors.left: true
        anchors.right: true
        exclusiveZone: Theme.barHeight
        implicitHeight: Theme.barHeight
        visible: true
        color: Theme.surface
        WlrLayershell.layer: WlrLayershell.Top
        WlrLayershell.namespace: "meridian-bar"

        Bar {
            id: barItem
            anchors.fill: parent
            wifiText: wifiLoader.item ? wifiLoader.item.stateText : "n/a"
            wifiConnected: wifiLoader.item ? !!wifiLoader.item.connected : false
            wifiOn: wifiLoader.item ? !!wifiLoader.item.wifiOn : false
            btText: btLoader.item ? btLoader.item.stateText : "n/a"
            btConnected: btLoader.item ? !!btLoader.item.connected : false
            btPowered: btLoader.item ? !!btLoader.item.powered : false
            batText: powerLoader.item ? powerLoader.item.stateText : "n/a"
            batCharging: powerLoader.item ? !!powerLoader.item.charging : false
        }
    }

    // Phase 1c lock module: lazily activated (Loader active=false
    // until first engage) and isolated so a lock failure cannot
    // blank the Bar (M16). The session lock surface is only created
    // while locked. Provisional Phase 1c IPC (OQ1 pending).
    Loader {
        id: lockLoader
        active: false
        sourceComponent: lockComponent

        onLoaded: {
            if (item) {
                item.screenReady = barWindow.screen !== null;
                if (shellRoot.lockPending) {
                    shellRoot.lockPending = false;
                    item.engage();
                }
            }
        }
    }

    IpcHandler {
        target: "meridian-lock"

        function engage(): string {
            shellRoot.lockPending = true;
            if (!lockLoader.active)
                lockLoader.active = true;
            if (lockLoader.item) {
                shellRoot.lockPending = false;
                return lockLoader.item.engage();
            }
            return "pending";
        }

        function status(): string {
            if (lockLoader.item)
                return lockLoader.item.status();
            return shellRoot.lockPending ? "pending" : "unlocked";
        }
    }

    Component {
        id: lockComponent

        Lock {
        }
    }

    // Phase 2 notifications: Notify (NotificationServer) created
    // at startup so Meridian claims org.freedesktop.Notifications
    // when it runs (unless MER_NO_NOTIFY=1). Toast UI inside stays
    // lazy until the first notification (Notify.qml).
    Loader {
        id: notifyLoader
        active: shellRoot.notifyEnabled
        sourceComponent: notifyComponent
    }

    Component {
        id: notifyComponent

        Notify {
        }
    }

    Loader {
        id: osdLoader
        active: shellRoot.osdEnabled
        sourceComponent: osdComponent
    }

    Component {
        id: osdComponent

        Osd {
        }
    }

    Loader {
        id: wifiLoader
        active: shellRoot.wifiEnabledModule
        sourceComponent: wifiComponent
    }

    Component {
        id: wifiComponent

        Wifi {
        }
    }

    Connections {
        target: barItem

        function onWifiClicked() {
            shellRoot.closeOtherPanels("wifi");
            if (wifiLoader.item)
                wifiLoader.item.togglePanel();
        }

        function onWifiRightClicked() {
            if (wifiLoader.item)
                wifiLoader.item.toggleRadio();
        }

        function onBtClicked() {
            shellRoot.closeOtherPanels("bt");
            if (btLoader.item)
                btLoader.item.togglePanel();
        }

        function onBtRightClicked() {
            if (btLoader.item)
                btLoader.item.toggleRadio();
        }

        function onBatClicked() {
            shellRoot.closeOtherPanels("power");
            if (powerLoader.item)
                powerLoader.item.togglePanel();
        }
    }

    Loader {
        id: powerLoader
        active: shellRoot.powerEnabledModule
        sourceComponent: powerComponent
    }

    Component {
        id: powerComponent

        Power {
        }
    }

    Loader {
        id: btLoader
        active: shellRoot.btEnabledModule
        sourceComponent: btComponent
    }

    Component {
        id: btComponent

        Bt {
        }
    }

    // Phase 5: one lazy picker surface (theme/wallpaper/cursor/bar).
    Loader {
        id: pickerLoader
        active: false
        sourceComponent: pickerComponent

        onLoaded: {
            if (item && shellRoot.pendingPickerMode !== "") {
                var m = shellRoot.pendingPickerMode;
                shellRoot.pendingPickerMode = "";
                item.openMode(m);
            }
        }
    }

    Component {
        id: pickerComponent

        Picker {
        }
    }

    IpcHandler {
        target: "meridian-picker"

        function open(mode: string): string {
            shellRoot.openPicker(mode);
            return pickerLoader.item && pickerLoader.item.visible
                   ? ("open:" + pickerLoader.item.mode) : "closed";
        }

        function close(): string {
            shellRoot.closePicker();
            return "closed";
        }

        function status(): string {
            return pickerLoader.item && pickerLoader.item.visible
                   ? pickerLoader.item.mode : "closed";
        }
    }

    // Panels opened through their own IPC also close the picker and
    // the other panels (one-dropdown rule, both directions).
    Connections {
        target: wifiLoader.item
        function onPanelOpened() { shellRoot.closeOtherPanels("wifi"); }
    }

    Connections {
        target: btLoader.item
        function onPanelOpened() { shellRoot.closeOtherPanels("bt"); }
    }

    Connections {
        target: powerLoader.item
        function onPanelOpened() { shellRoot.closeOtherPanels("power"); }
    }

    Connections {
        target: barWindow
        function onScreenChanged() {
            if (lockLoader.item)
                lockLoader.item.screenReady = barWindow.screen !== null;
        }
    }
}
