import QtQuick
import ".."

// Uppercase, letter-spaced section heading (muted by default).
Text {
    id: root

    property color tint: Theme.muted

    color: tint
    font.family: Theme.fontFamily
    font.pixelSize: Theme.typeSmall
    font.letterSpacing: 1.2
    font.capitalization: Font.AllUppercase
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
}
