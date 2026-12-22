import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "."
import "bar"
import "lock"
import "notify"
import "osd"
import "wifi"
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

    PanelWindow {
        id: barWindow
        anchors.top: true
        anchors.left: true
        anchors.right: true
        exclusiveZone: Theme.barHeight
        implicitHeight: Theme.barHeight
        visible: true
        // Opaque window background (not "transparent"): the bar is a
        // solid strip by design, and an opaque window color ensures
        // the mapped surface buffer paints Theme.surfaceColor even
        // if child presentation hiccups. The Bar's own root Rectangle
        // uses the same color, so this changes no appearance.
        color: Theme.surfaceColor
        WlrLayershell.layer: WlrLayershell.Top
        WlrLayershell.namespace: "meridian-bar"

        Bar {
            id: barItem
            anchors.fill: parent
            wifiText: wifiLoader.item ? wifiLoader.item.stateText : "n/a"
            wifiConnected: wifiLoader.item ? wifiLoader.item.connected : false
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
            if (wifiLoader.item)
                wifiLoader.item.togglePanel();
        }

        function onWifiRightClicked() {
            if (wifiLoader.item)
                wifiLoader.item.toggleRadio();
        }
    }

    Connections {
        target: barWindow
        function onScreenChanged() {
            if (lockLoader.item)
                lockLoader.item.screenReady = barWindow.screen !== null;
        }
    }
}
