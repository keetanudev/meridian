import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import ".."

// Toast stack (Phase 2, restyled 4.5): top-right, max 3 visible,
// click dismisses, auto-expires via the notification's own
// expireTimeout (5s default). No notification center/history.
// No BackgroundEffect.blurRegion anywhere (M3).
//
// Motion: enter slides in from the right (+24 -> 0) with a 0.98 -> 1
// scale and fade; remaining toasts animate their y when the stack
// reflows. Critical urgency shows an error border and pulses once.
// Exit is the surface unmapping / delegate destruction, so no exit
// animation is claimed here.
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
    margins.top: 4
    margins.right: 8
    implicitWidth: 340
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
        spacing: Theme.space2

        Repeater {
            model: root.items

            delegate: Item {
                id: toast

                required property var modelData

                readonly property bool critical: modelData.urgency === NotificationUrgency.Critical
                property bool entered: false

                width: 340
                height: card.height
                x: entered ? 0 : 24
                opacity: entered ? 1 : 0
                scale: entered ? 1 : 0.98
                transformOrigin: Item.Right

                Behavior on x {
                    NumberAnimation {
                        duration: Theme.motionOverlay
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveMove
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        duration: Theme.motionOverlay
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEnter
                    }
                }
                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.motionOverlay
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEnter
                    }
                }
                // Stack reflow when an older toast leaves.
                Behavior on y {
                    NumberAnimation {
                        duration: Theme.motionBase
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEnter
                    }
                }

                Component.onCompleted: entered = true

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

                PanelCard {
                    id: card
                    width: toast.width
                    open: true
                    padding: Theme.space3
                    contentSpacing: Theme.space1
                    borderColor: toast.critical ? Theme.error : Theme.border

                    Row {
                        width: parent.width
                        spacing: Theme.space2

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: toast.critical ? "󰂚" : "󰂚"
                            size: 14
                            tint: toast.critical ? Theme.error : Theme.accent
                        }

                        Text {
                            width: Math.max(0, parent.width - 14 - parent.spacing)
                            text: modelData.summary
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeBase
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        width: parent.width
                        visible: modelData.body !== ""
                        text: modelData.body
                        color: Theme.textDim
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.typeSmall
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: modelData.appName
                        color: Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.typeSmall
                    }
                }

                // Critical: one 160ms pulse of the error border, no loop.
                Rectangle {
                    anchors.fill: card
                    radius: card.radius
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.error
                    opacity: 0

                    NumberAnimation on opacity {
                        running: toast.critical
                        from: 0.6
                        to: 1
                        duration: 160
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEnter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: modelData.dismiss()
                }
            }
        }
    }
}
