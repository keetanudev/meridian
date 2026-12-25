import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."

// Power dropdown panel (Phase 4c). Full-screen transparent
// backdrop (click-away closes) + card top-right under the bar.
// Presentational state only; actions go out as signals to
// Power.qml. Sliders are custom (no QtQuick.Controls machinery).
// No BackgroundEffect.blurRegion (M3), no polling timers.
PanelWindow {
    id: root

    property int batteryPct: -1
    property string batteryStatus: ""
    property bool batteryPresent: false
    property var profilesList: []
    property string currentProfile: ""
    property bool profilesAvailable: false
    property int brightnessPct: -1
    property bool brightnessAvailable: false
    property real volumeLevel: 0

    signal profileRequested(string name)
    signal brightnessRequested(int pct)
    signal volumeRequested(real level)
    signal closeRequested()


    // Exit choreography: requestClose() runs the card exit animation
    // (PanelCard `open=false`, Theme.motionFast/curveExit) and only
    // then unmaps the surface. Instant under MER_REDUCE_MOTION=1.
    property bool closing: false

    Timer {
        id: closeTimer
        interval: Theme.motionFast
        running: false
        repeat: false
        onTriggered: {
            root.visible = false;
            root.closing = false;
            card.open = true;
        }
    }

    function requestClose(instant) {
        if (!root.visible)
            return;
        if (instant || Theme.reduceMotion) {
            closeTimer.stop();
            root.closing = false;
            card.open = true;
            root.visible = false;
            return;
        }
        root.closing = true;
        card.open = false;
        closeTimer.restart();
    }

    function cancelClose() {
        closeTimer.stop();
        root.closing = false;
        card.open = true;
    }

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusiveZone: 0
    color: "transparent"
    visible: false
    focusable: true
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "meridian-power-panel"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    Shortcut {
        sequence: "Escape"
        onActivated: root.closeRequested()
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeRequested()
    }

    PanelCard {
        id: card
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.space2  // 8px below bar (layer anchor already clears its 24px exclusive zone)
        anchors.rightMargin: Theme.space2
        title: "Power"
        icon: "󰐥"
        maxHeight: root.height * 0.6

        // ------------------------------------------------ battery
        PanelRow {
            width: parent.width
            visible: root.batteryPresent
            rowHeight: 56

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                spacing: Theme.space2

                Row {
                    width: parent.width
                    spacing: Theme.space2

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "󰁹"
                        size: Theme.iconSize
                        tint: root.batteryStatus === "Charging" ? Theme.success : Theme.text
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.batteryPct >= 0 ? root.batteryPct + "%" : "n/a"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.typeEmphasis
                        font.weight: Font.Medium
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.batteryStatus
                        color: Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.typeSmall
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 4
                    radius: Theme.radiusPill
                    color: Theme.surfaceAlt

                    Rectangle {
                        width: Math.max(0, Math.min(1, root.batteryPct / 100)) * parent.width
                        height: parent.height
                        radius: Theme.radiusPill
                        color: root.batteryStatus === "Charging" ? Theme.success
                               : (root.batteryPct <= 15 ? Theme.error : Theme.accent)

                        Behavior on width {
                            NumberAnimation {
                                duration: Theme.motionBase
                                easing.type: Easing.Bezier
                                easing.bezierCurve: Theme.curveMove
                            }
                        }
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: !root.batteryPresent
            horizontalAlignment: Text.AlignHCenter
            text: "No battery"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Divider { width: parent.width; verticalMargin: 0 }

        // ------------------------------------------------ profiles
        SectionTitle { text: "Profile" }

        Flow {
            width: parent.width
            spacing: Theme.space2
            visible: root.profilesAvailable

            Repeater {
                model: root.profilesList

                delegate: PillButton {
                    required property var modelData
                    label: modelData
                    primary: modelData === root.currentProfile
                    onClicked: root.profileRequested(modelData)
                }
            }
        }

        Text {
            width: parent.width
            visible: !root.profilesAvailable
            text: "Power profiles unavailable"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Divider { width: parent.width; verticalMargin: 0 }

        // ------------------------------------------------ sliders
        Text {
            width: parent.width
            visible: !root.brightnessAvailable
            text: "Brightness unavailable"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        SliderRow {
            width: parent.width
            visible: root.brightnessAvailable
            label: "Brightness"
            value: root.brightnessPct >= 0 ? root.brightnessPct / 100 : 0
            onChanged: function (v) { root.brightnessRequested(Math.round(v * 100)); }
        }

        SliderRow {
            width: parent.width
            label: "Volume"
            value: Math.max(0, Math.min(1, root.volumeLevel))
            onChanged: function (v) { root.volumeRequested(v); }
        }
    }
}
