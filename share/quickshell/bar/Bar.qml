import QtQuick
import Quickshell.Hyprland
import ".."

// Meridian Bar — Phase 1a.
//
// Left: Hyprland workspaces. Center: HH:MM clock (layout-centered).
// Right: placeholder labels only (wifi / bluetooth / pulseaudio /
// battery / power) — no real data wired yet.
//
// The Bar owns no notifications, OSD, lock, or pickers. Each cluster
// is its own Component loaded through a Loader, so one bad cluster
// cannot blank the whole bar.
Rectangle {
    id: root
    color: Theme.surfaceColor

    // Phase 4a: real Wi-Fi state bound from shell.qml (Wifi module).
    property string wifiText: "WiFi"
    property bool wifiConnected: false

    signal wifiClicked()
    signal wifiRightClicked()

    // Accent hairline along the bottom edge of the bar.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.accentColor
        opacity: 0.35
    }

    // ------------------------------------------------------------ left
    Loader {
        id: workspacesLoader
        anchors.left: parent.left
        anchors.leftMargin: 8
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

            Row {
                id: wsRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    model: wsRoot.wsCount

                    delegate: Item {
                        required property var modelData
                        readonly property int num: modelData + 1
                        readonly property bool isActive: num === wsRoot.activeId
                        readonly property bool isOccupied: wsRoot.occupiedIds[num] === true

                        width: 26
                        height: Theme.barHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 4
                            anchors.bottomMargin: 4
                            radius: Theme.radius
                            color: Theme.accentColor
                            opacity: 0.28
                            visible: isActive
                        }

                        Text {
                            anchors.centerIn: parent
                            text: num
                            color: isActive ? Theme.accentColor
                                            : (isOccupied ? Theme.textColor : Theme.mutedColor)
                            font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                            font.pixelSize: Theme.fontSize
                            font.bold: isActive || isOccupied
                        }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------- center
    // Layout-centered on the bar itself (never a ghost mirror of the
    // left/right clusters), so it stays centered at any width.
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

            font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
            font.pixelSize: Theme.fontSize
            color: Theme.textColor
        }
    }

    // ----------------------------------------------------------- right
    // Wi-Fi is real since Phase 4a (bound state, click opens the
    // panel, right-click toggles the radio). BT/VOL/BAT/PWR remain
    // text placeholders. No Nerd Font icons yet.
    Loader {
        id: rightLoader
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: item ? item.implicitWidth : 0
        sourceComponent: rightComponent
    }

    Component {
        id: rightComponent

        Row {
            spacing: 14

            Text {
                width: 90
                text: root.wifiText
                color: root.wifiConnected ? Theme.textColor : Theme.mutedColor
                font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                font.pixelSize: Theme.fontSize
                font.bold: root.wifiConnected
                elide: Text.ElideRight

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: function (mouse) {
                        if (mouse.button === Qt.RightButton)
                            root.wifiRightClicked();
                        else
                            root.wifiClicked();
                    }
                }
            }

            Repeater {
                model: ["BT", "VOL", "BAT", "PWR"]

                delegate: Text {
                    required property var modelData
                    text: modelData
                    color: Theme.mutedColor
                    font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                    font.pixelSize: Theme.fontSize
                }
            }
        }
    }
}
