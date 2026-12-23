import QtQuick
import ".."

// Minimal slider row (label + value + track/fill drag). No Controls
// import. The fill/thumb follow the pointer directly while dragging
// (no lagging Behavior) and animate only for external value changes.
Item {
    id: sliderRoot

    property string label: ""
    property real value: 0
    signal changed(real v)

    width: parent ? parent.width : 300
    height: 44

    readonly property real clamped: Math.max(0, Math.min(1, value))

    Text {
        id: labelText
        anchors.left: parent.left
        anchors.top: parent.top
        text: sliderRoot.label
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.typeSmall
    }

    Text {
        anchors.right: parent.right
        anchors.top: parent.top
        text: Math.round(sliderRoot.clamped * 100) + "%"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.typeSmall
    }

    Rectangle {
        id: track
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        height: 6
        radius: Theme.radiusPill
        color: Theme.surfaceAlt

        Rectangle {
            id: fill
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: sliderRoot.clamped * parent.width
            radius: Theme.radiusPill
            color: Theme.accent

            Behavior on width {
                enabled: !trackMouse.pressed
                NumberAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveMove
                }
            }
        }

        Rectangle {
            id: thumb
            x: sliderRoot.clamped * (parent.width - width)
            anchors.verticalCenter: parent.verticalCenter
            width: 12
            height: 12
            radius: Theme.radiusPill
            color: Theme.text
            border.width: 2
            border.color: Theme.surface
            scale: trackMouse.containsMouse ? 1.12 : 1.0

            Behavior on x {
                enabled: !trackMouse.pressed
                NumberAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveMove
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }
        }

        MouseArea {
            id: trackMouse
            anchors.fill: parent
            hoverEnabled: true
            function applyPos(mouse) {
                var pct = Math.max(0, Math.min(1, mouse.x / width));
                sliderRoot.value = pct;
                sliderRoot.changed(pct);
            }
            onPressed: applyPos(mouse)
            onPositionChanged: {
                if (pressed)
                    applyPos(mouse);
            }
        }
    }
}
