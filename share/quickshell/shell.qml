import Quickshell
import Quickshell.Wayland
import "."
import "bar"
import QtQuick

ShellRoot {
    PanelWindow {
        anchors.top: true
        anchors.left: true
        anchors.right: true
        exclusiveZone: Theme.barHeight
        implicitHeight: Theme.barHeight
        visible: true
        // Opaque window background (not "transparent"): the bar is a
        // solid strip by design, and an opaque window color ensures
        // the mapped surface buffer paints Theme.surfaceColor even
        // if child presentation hiccups. The Bar's own root Rectangle
        // uses the same color, so this changes no appearance.
        color: Theme.surfaceColor
        WlrLayershell.layer: WlrLayershell.Top
        WlrLayershell.namespace: "meridian-bar"

        Bar {
            anchors.fill: parent
        }
    }
}
