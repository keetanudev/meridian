import QtQuick
import Quickshell.Services.Notifications

// Notification module (Phase 2). The NotificationServer is created
// with this component (shell.qml instantiates Notify at startup
// unless MER_NO_NOTIFY=1) so Meridian claims
// org.freedesktop.Notifications when the shell runs. If Mako (or
// another daemon) already owns the name, the server simply does
// not acquire it — no crash, no steal (verified on QS 0.3.2).
//
// The toast UI is behind a lazy Loader (active=false until the
// first notification): eagerly creating toast windows/PamContext-
// style machinery cost real PSS in Phase 1c. A toast failure is
// isolated to this Loader and cannot blank the Bar (M16).
Item {
    id: root

    property var pendingNotification: null

    NotificationServer {
        id: server
        bodySupported: true
        keepOnReload: false

        onNotification: function (notification) {
            notification.tracked = true;
            console.log("meridian-notify: " + notification.appName + ": " + notification.summary);
            if (!toastsLoader.active)
                toastsLoader.active = true;
            if (toastsLoader.item) {
                toastsLoader.item.addNotification(notification);
            } else {
                root.pendingNotification = notification;
            }
        }
    }

    Loader {
        id: toastsLoader
        active: false
        sourceComponent: toastsComponent

        onLoaded: {
            if (item && root.pendingNotification) {
                item.addNotification(root.pendingNotification);
                root.pendingNotification = null;
            }
        }
    }

    Component {
        id: toastsComponent

        Toasts {
        }
    }
}
