import QtQuick
import ".."

// List row shell: 36px tall, 8px radius, hover elevation.
// Declare the row's own content (Row/Column/Text) as children.
Rectangle {
    id: root

    property int rowHeight: 36
    property int horizontalPadding: Theme.space3
    property bool selected: false

    default property alias contentData: inner.data

    implicitHeight: rowHeight
    height: rowHeight
    radius: Theme.radiusRow
    color: selected ? Theme.accentDim
                    : (hover.hovered ? Theme.surfaceElevated : "transparent")

    Behavior on color {
        ColorAnimation {
            duration: Theme.motionFast
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEnter
        }
    }

    HoverHandler {
        id: hover
    }

    Item {
        id: inner
        anchors.fill: parent
        anchors.leftMargin: root.horizontalPadding
        anchors.rightMargin: root.horizontalPadding
        anchors.topMargin: 2
        anchors.bottomMargin: 2
    }
}
