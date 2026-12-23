import QtQuick
import ".."

// Text input shell: 32px, 8px radius, surfaceAlt, animated focus ring.
Rectangle {
    id: root

    property alias textInput: input
    property alias text: input.text
    property alias readOnly: input.readOnly
    property alias echoMode: input.echoMode
    property string placeholder: ""
    property bool showError: false

    signal accepted()

    implicitHeight: 32
    radius: Theme.radiusRow
    color: Theme.surfaceAlt
    border.width: 1
    border.color: root.showError ? Theme.error : (input.activeFocus ? Theme.accent : Theme.border)

    Behavior on border.color {
        ColorAnimation {
            duration: Theme.motionFast
            easing.type: Easing.Bezier
            easing.bezierCurve: input.activeFocus ? Theme.curveEnter : Theme.curveExit
        }
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: Theme.space3
        anchors.rightMargin: Theme.space3
        verticalAlignment: Text.AlignVCenter
        color: Theme.text
        selectionColor: Theme.accentDim
        selectedTextColor: Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: Theme.typeBase
        selectByMouse: true
        onAccepted: root.accepted()
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        x: Theme.space3
        visible: input.text === ""
        text: root.placeholder
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.typeBase
    }
}
