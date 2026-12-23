import QtQuick
import ".."

// 1px hairline with 8px of vertical breathing room by default.
Item {
    id: root

    property int verticalMargin: 8

    implicitHeight: 1 + verticalMargin * 2
    height: implicitHeight

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 1
        color: Theme.border
    }
}
