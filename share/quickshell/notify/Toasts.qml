import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import ".."

// Toast stack (Phase 2): top-right, max 3 visible, click dismisses,
// auto-expires via the notification's own expireTimeout (5s
// default). No notification center/history (out of scope).
// No BackgroundEffect.blurRegion anywhere (M3 lesson).
PanelWindow {
    id: root

    property var items: []

    function addNotification(notification) {
        var arr = items.slice();
        arr.push(notification);
        while (arr.length > 3) {
            var old = arr.shift();
            old.dismiss();
        }
        items = arr;
    }

    function removeNotification(notification) {
        var arr = [];
        for (var i = 0; i < items.length; i++) {
            if (items[i] !== notification)
                arr.push(items[i]);
        }
        items = arr;
    }

    anchors.top: true
    anchors.right: true
    margins.top: Theme.barHeight + 8
    margins.right: 8
    implicitWidth: 320
    implicitHeight: items.length > 0 ? toastColumn.implicitHeight : 1
    exclusiveZone: 0
    color: "transparent"
    visible: items.length > 0
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "meridian-toasts"

    Column {
        id: toastColumn
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 6

        Repeater {
            model: root.items

            delegate: Rectangle {
                required property var modelData

                width: 320
                height: cardColumn.implicitHeight + 16
                radius: Theme.radius
                color: Theme.surfaceColor
                border.color: modelData.urgency === NotificationUrgency.Critical ? Theme.accentColor : Theme.mutedColor
                border.width: modelData.urgency === NotificationUrgency.Critical ? 2 : 1

                Connections {
                    target: modelData
                    function onClosed(reason) { root.removeNotification(modelData); }
                }

                Timer {
                    interval: modelData.expireTimeout > 0 ? modelData.expireTimeout : 5000
                    running: true
                    repeat: false
                    onTriggered: modelData.expire()
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: modelData.dismiss()
                }

                Column {
                    id: cardColumn
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 2

                    Text {
                        width: parent.width
                        text: modelData.summary
                        color: Theme.textColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        visible: modelData.body !== ""
                        text: modelData.body
                        color: Theme.textColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: modelData.appName
                        color: Theme.mutedColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                    }
                }
            }
        }
    }
}
