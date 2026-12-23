import QtQuick
import ".."

// 36x20 switch: 16px thumb, 999 radius, no text inside.
Item {
    id: root

    property bool checked: false
    property bool interactive: true

    signal toggled()

    implicitWidth: 36
    implicitHeight: 20

    Rectangle {
        id: track
        anchors.fill: parent
        radius: Theme.radiusPill
        color: root.checked ? Theme.accent : Theme.surfaceAlt

        Behavior on color {
            ColorAnimation {
                duration: Theme.motionFast
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveEnter
            }
        }
    }

    Rectangle {
        id: thumb
        width: 16
        height: 16
        y: 2
        x: root.checked ? parent.width - width - 2 : 2
        radius: Theme.radiusPill
        color: root.checked ? Theme.accentText : Theme.textDim

        Behavior on x {
            NumberAnimation {
                duration: Theme.motionFast
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveSpring
            }
        }
    }

    TapHandler {
        onTapped: {
            if (!root.interactive)
                return;
            root.checked = !root.checked;
            root.toggled();
        }
    }
}
