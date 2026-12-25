import QtQuick
import Quickshell.Hyprland
import ".."

// Meridian Bar (Phase 4.5 visual pass).
//
// Left: Hyprland workspaces (sliding accent pill). Center: HH:MM
// clock, layout-centered on the bar (M12). Right: Nerd Font icon
// modules with hover/press micro-interactions and text tooltips.
//
// The bar owns no notifications, OSD, lock, or pickers. Each
// cluster is its own Component loaded through a Loader, so one bad
// cluster cannot blank the whole bar. State properties
// (wifiText/btText/batText…) stay in place for the module tests;
// only their presentation changed from text to icons.
Rectangle {
    id: root
    color: Theme.surface

    // Phase 4a: real Wi-Fi state bound from shell.qml (Wifi module).
    property string wifiText: "WiFi"
    property bool wifiConnected: false
    property bool wifiOn: false

    signal wifiClicked()
    signal wifiRightClicked()

    // Phase 4b: real Bluetooth state bound from shell.qml (Bt module).
    property string btText: "BT"
    property bool btConnected: false
    property bool btPowered: false

    signal btClicked()
    signal btRightClicked()

    // Phase 4c: real battery state bound from shell.qml (Power module).
    property string batText: "BAT"
    property bool batCharging: false

    signal batClicked()

    // Volume/Power bar modules open the existing Power panel (which
    // hosts the volume slider); no separate panel is introduced.
    signal volumeClicked()
    signal powerClicked()

    // Bottom hairline.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.border
    }

    // ------------------------------------------------------------ left
    Loader {
        id: workspacesLoader
        anchors.left: parent.left
        anchors.leftMargin: Theme.space2
        anchors.verticalCenter: parent.verticalCenter
        width: item ? item.implicitWidth : 0
        sourceComponent: workspacesComponent
    }

    Component {
        id: workspacesComponent

        Item {
            id: wsRoot
            implicitWidth: wsRow.implicitWidth
            implicitHeight: Theme.barHeight

            readonly property int activeId: {
                try {
                    var fw = Hyprland.focusedWorkspace;
                    return fw ? fw.id : -1;
                } catch (e) {
                    return -1;
                }
            }

            readonly property var occupiedIds: {
                var m = {};
                try {
                    var vals = Hyprland.workspaces.values || [];
                    for (var i = 0; i < vals.length; i++) {
                        if (vals[i].id >= 1)
                            m[vals[i].id] = true;
                    }
                } catch (e) {
                }
                return m;
            }

            readonly property int wsCount: {
                var n = 5;
                try {
                    for (var k in occupiedIds) {
                        var id = parseInt(k);
                        if (id > n)
                            n = id;
                    }
                    if (activeId > n)
                        n = activeId;
                } catch (e) {
                }
                return n;
            }

            readonly property int wsWidth: 24
            readonly property int wsGap: 2

            // The Hyprland service populates asynchronously once its
            // event socket connects; refresh once immediately and
            // once more after connect (verified against 0.3.2).
            Component.onCompleted: {
                try {
                    Hyprland.refreshWorkspaces();
                    Hyprland.refreshMonitors();
                    Hyprland.refreshToplevels();
                } catch (e) {
                }
            }
            Timer {
                interval: 2000
                running: true
                onTriggered: {
                    try {
                        Hyprland.refreshWorkspaces();
                        Hyprland.refreshMonitors();
                        Hyprland.refreshToplevels();
                    } catch (e) {
                    }
                }
            }

            // Sliding active pill, behind the numbers.
            Rectangle {
                id: activePill
                width: wsRoot.wsWidth
                height: Theme.barHeight - 8
                y: 4
                radius: Theme.radiusChip
                color: Theme.accent
                visible: wsRoot.activeId >= 1
                x: wsRoot.activeId >= 1 ? (wsRoot.activeId - 1) * (wsRoot.wsWidth + wsRoot.wsGap) : 0

                Behavior on x {
                    NumberAnimation {
                        duration: Theme.motionFast
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveMove
                    }
                }
                Behavior on width {
                    NumberAnimation {
                        duration: Theme.motionBase
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEnter
                    }
                }
            }

            Row {
                id: wsRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: wsRoot.wsGap

                Repeater {
                    model: wsRoot.wsCount

                    delegate: Item {
                        required property var modelData
                        readonly property int num: modelData + 1
                        readonly property bool isActive: num === wsRoot.activeId
                        readonly property bool isOccupied: wsRoot.occupiedIds[num] === true

                        width: wsRoot.wsWidth
                        height: Theme.barHeight

                        Text {
                            anchors.centerIn: parent
                            text: num
                            color: isActive ? Theme.accentText
                                           : (isOccupied ? Theme.text : Theme.muted)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeBase
                            font.bold: isActive || isOccupied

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
            }
        }
    }

    // ---------------------------------------------------------- center
    // Layout-centered on the bar itself (never a ghost mirror of the
    // left/right clusters), so it stays centered at any width (M12).
    Loader {
        id: clockLoader
        anchors.centerIn: parent
        sourceComponent: clockComponent
    }

    Component {
        id: clockComponent

        Text {
            id: clockText

            function updateClock() {
                var d = new Date();
                var hh = (d.getHours() < 10 ? "0" : "") + d.getHours();
                var mm = (d.getMinutes() < 10 ? "0" : "") + d.getMinutes();
                text = hh + ":" + mm;
            }

            Component.onCompleted: updateClock()

            Timer {
                interval: 1000
                running: true
                repeat: true
                onTriggered: clockText.updateClock()
            }

            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeEmphasis
            font.weight: Font.Medium
            font.letterSpacing: 0.5
            color: Theme.text
        }
    }

    // ----------------------------------------------------------- right
    Loader {
        id: rightLoader
        anchors.right: parent.right
        anchors.rightMargin: Theme.space2
        anchors.verticalCenter: parent.verticalCenter
        width: item ? item.implicitWidth : 0
        sourceComponent: rightComponent
    }

    Component {
        id: rightComponent

        Row {
            spacing: Theme.space1

            ModuleButton {
                glyph: root.wifiOn ? "󰖩" : "󰤭"
                label: "Wi-Fi"
                detail: root.wifiText
                active: root.wifiConnected
                onClicked: root.wifiClicked()
                onRightClicked: root.wifiRightClicked()
            }

            ModuleButton {
                glyph: root.btPowered ? "󰂯" : "󰂲"
                label: "Bluetooth"
                detail: root.btText
                active: root.btPowered
                onClicked: root.btClicked()
                onRightClicked: root.btRightClicked()
            }

            ModuleButton {
                glyph: "󰕾"
                label: "Volume"
                onClicked: root.volumeClicked()
            }

            ModuleButton {
                glyph: "󰁹"
                label: "Battery"
                detail: root.batText
                active: root.batCharging
                onClicked: root.batClicked()
            }

            ModuleButton {
                glyph: "󰐥"
                label: "Power"
                onClicked: root.powerClicked()
            }
        }
    }

    // Icon module: compact padding, hover pill, press dim, accent
    // tint. No scaling, so hovering never nudges the bar layout.
    component ModuleButton: Item {
        id: mb

        property string glyph: ""
        property string label: ""
        property string detail: ""
        property bool active: false

        signal clicked()
        signal rightClicked()

        width: moduleIcon.implicitWidth + 12
        height: Theme.barHeight

        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.description: detail

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: 20
            radius: Theme.radiusChip
            color: moduleMouse.containsMouse ? Theme.surfaceElevated : "transparent"
            opacity: moduleMouse.pressed ? 0.7 : 1.0

            Behavior on color {
                ColorAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }
        }

        Icon {
            id: moduleIcon
            anchors.centerIn: parent
            glyph: mb.glyph
            size: Theme.iconSize
            tint: moduleMouse.containsMouse ? Theme.accent
                                            : (mb.active ? Theme.text : Theme.textDim)

            Behavior on tint {
                ColorAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }
        }

        MouseArea {
            id: moduleMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function (mouse) {
                if (mouse.button === Qt.RightButton)
                    mb.rightClicked();
                else
                    mb.clicked();
            }
        }
    }
}
