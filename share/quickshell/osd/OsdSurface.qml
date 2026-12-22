import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."

// Volume OSD surface (Phase 3): thin bar, top-center under the
// Bar, no background pill beyond the track itself, no text/icon.
// Unmuted = solid Theme.textColor fill; muted = dim (35%).
// Fill chases the new level with an exponential ease (sanctioned
// M13 exception for the OSD chase: 220 ms OutExpo, inside the
// 200 ms layer baseline tolerance). Auto-hides after ~1.6 s and
// unmaps completely (visible=false), leaving no layer surface.
// No BackgroundEffect.blurRegion (M3).
PanelWindow {
    id: root

    property real level: 0
    property bool muted: false

    anchors.top: true
    anchors.left: true
    anchors.right: true
    margins.top: Theme.barHeight + 8
    margins.left: screen ? Math.max(0, (screen.width - implicitWidth) / 2) : 0
    margins.right: screen ? Math.max(0, (screen.width - implicitWidth) / 2) : 0
    implicitWidth: 280
    implicitHeight: 12
    exclusiveZone: 0
    color: "transparent"
    visible: false
    WlrLayershell.layer: WlrLayershell.Top
    WlrLayershell.namespace: "meridian-osd"

    function show(newLevel, newMuted) {
        muted = newMuted;
        level = Math.max(0, Math.min(1, newLevel));
        visible = true;
        hideTimer.restart();
    }

    Timer {
        id: hideTimer
        interval: 1600
        running: false
        repeat: false
        onTriggered: root.visible = false
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius
        color: Theme.surfaceColor

        Rectangle {
            id: fill
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * root.level
            radius: Theme.radius
            color: Theme.textColor
            opacity: root.muted ? 0.35 : 1.0

            Behavior on width {
                NumberAnimation {
                    duration: 220
                    easing.type: Easing.OutExpo
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }
        }
    }
}
