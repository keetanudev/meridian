import QtQuick
import ".."

// Nerd Font glyph. Set `glyph` to the icon codepoint.
Text {
    id: root

    property string glyph: ""
    property int size: Theme.iconSize
    property color tint: Theme.text

    text: glyph
    color: tint
    font.family: Theme.fontFamily
    font.pixelSize: size
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter
    renderType: Text.NativeRendering
}
