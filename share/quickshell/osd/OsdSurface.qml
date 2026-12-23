import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."

// Volume OSD surface (Phase 3, restyled 4.5): thin bar, top-center
// under the Bar, no card background beyond the track itself, no
// text/icon. Unmuted = solid Theme.text fill; muted = 35% dim.
// Fill chases the new level with an exponential ease (sanctioned
// M13 exception for the OSD chase: 160 ms OutExpo). Show fades in
// 120 ms, hide fades out 160 ms and then unmaps completely
// (visible=false), leaving no layer surface. No
// BackgroundEffect.blurRegion (M3).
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
        if (!visible) {
            track.opacity = 0;
            visible = true;
        }
        // Keep the OSD steady across rapid volume ticks: restarting a
        // from-0 fade on every change made it blink. The fade now only
        // brings the current opacity up to 1, so an already-visible OSD
        // just updates its fill.
        fadeOut.stop();
        fadeIn.restart();
        hideTimer.restart();
    }

    Timer {
        id: hideTimer
        interval: 1600
        running: false
        repeat: false
        onTriggered: fadeOut.start()
    }

    NumberAnimation {
        id: fadeIn
        target: track
        property: "opacity"
        to: 1
        duration: Theme.reduceMotion ? 0 : 120
        easing.type: Easing.Bezier
        easing.bezierCurve: Theme.curveEnter
    }

    SequentialAnimation {
        id: fadeOut
        NumberAnimation {
            target: track
            property: "opacity"
            to: 0
            duration: Theme.reduceMotion ? 0 : 160
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveExit
        }
        ScriptAction { script: root.visible = false }
    }

    Rectangle {
        id: track
        anchors.fill: parent
        radius: Theme.radiusPill
        color: Theme.surfaceAlt
        opacity: 0

        Rectangle {
            id: fill
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * root.level
            radius: Theme.radiusPill
            color: Theme.text
            opacity: root.muted ? 0.35 : 1.0

            Behavior on width {
                NumberAnimation {
                    duration: Theme.reduceMotion ? 0 : 160
                    easing.type: Easing.OutExpo
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.motionBase
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }

            Behavior on color {
                ColorAnimation {
                    duration: Theme.motionBase
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }
        }
    }
}
