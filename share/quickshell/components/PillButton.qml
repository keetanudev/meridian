import QtQuick
import ".."

// Pill button: 28px tall, 999 radius, 1px border.
// primary = accent fill + accentText label.
Rectangle {
    id: root

    property string label: ""
    property bool primary: false
    property bool interactive: true

    signal clicked()

    implicitWidth: labelText.implicitWidth + Theme.space6
    implicitHeight: 28
    radius: Theme.radiusPill
    color: primary ? Theme.accent
                   : (hover.hovered && interactive ? Theme.surfaceElevated : "transparent")
    border.width: 1
    border.color: primary ? Theme.accent
                          : (interactive ? Theme.border : Qt.rgba(Theme.muted.r, Theme.muted.g, Theme.muted.b, 0.5))
    opacity: interactive ? 1 : 0.55

    Behavior on color {
        ColorAnimation {
            duration: Theme.motionFast
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEnter
        }
    }

    Text {
        id: labelText
        anchors.centerIn: parent
        text: root.label
        color: root.primary ? Theme.accentText : Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: Theme.typeSmall
    }

    HoverHandler {
        id: hover
    }

    TapHandler {
        onTapped: {
            if (root.interactive)
                root.clicked();
        }
    }
}
