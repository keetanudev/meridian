import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Bluetooth
import ".."

// Bluetooth dropdown panel (Phase 4b). Full-screen transparent
// backdrop (click-away closes) + card top-right under the bar.
// Devices are plain objects {address,name,connected,paired}
// supplied by Bt.qml (native or MER_BTCTL backend) or by tests.
// This file owns the attempt state machine: one in-flight
// connect per MAC, double-submit ignored, one-shot 20s timeout,
// every failure clears `connecting` with a retryable error.
// No polling timers (the attempt timeout is one-shot, R7).
// No BackgroundEffect.blurRegion (M3).
PanelWindow {
    id: root

    property var devicesModel: []
    property bool powered: false
    property bool adapterKnown: true
    property bool scanning: false

    property bool connecting: false
    property string connectingAddr: ""
    property var attemptNetwork: null
    property string errorText: ""
    // One-shot per-attempt timeout. Overridable for tests.
    property int attemptTimeoutMs: 20000

    // Test/observability counters.
    property int connectCalls: 0
    property int ignoredClicks: 0

    signal connectRequested(string address)
    signal disconnectRequested(string address)
    signal forgetRequested(string address)
    signal powerToggleRequested()
    signal scanToggleRequested()
    signal closeRequested()

    function findDevice(address) {
        for (var i = 0; i < devicesModel.length; i++) {
            if (devicesModel[i].address === address)
                return devicesModel[i];
        }
        return null;
    }

    function forgetDevice(device) {
        if (device)
            forgetRequested(device.address);
    }

    function activateDevice(device) {
        if (!device)
            return;
        if (connecting) {
            ignoredClicks++;
            console.log("bt-panel: ignoring click while connecting to " + connectingAddr);
            return;
        }
        if (device.connected) {
            disconnectRequested(device.address);
            return;
        }
        errorText = "";
        // Re-lookup by MAC: never act on a stale device object.
        var fresh = findDevice(device.address) || device;
        attemptNetwork = fresh;
        connecting = true;
        connectingAddr = fresh.address;
        connectCalls++;
        attemptTimer.restart();
        connectRequested(fresh.address);
    }

    function finishAttempt(success, message) {
        console.log("bt-panel: finishAttempt success=" + success + " msg='" + message + "' addr=" + connectingAddr);
        attemptTimer.stop();
        connecting = false;
        connectingAddr = "";
        attemptNetwork = null;
        errorText = success ? "" : message;
    }

    function cancelAttempt() {
        attemptTimer.stop();
        connecting = false;
        connectingAddr = "";
        errorText = "";
    }

    Timer {
        id: attemptTimer
        interval: root.attemptTimeoutMs
        running: false
        repeat: false
        onTriggered: {
            if (root.connecting)
                root.finishAttempt(false, "Connection timed out");
        }
    }

    // Attempt completion from the device itself (native devices and
    // mock objects alike): connected wins, Disconnected without a
    // connection is a failure. Timeout above is the backstop.
    Connections {
        target: root.attemptNetwork

        function onConnectedChanged() {
            var net = root.attemptNetwork;
            if (net && net.connected && root.connecting)
                root.finishAttempt(true, "");
        }

        function onStateChanged() {
            var net = root.attemptNetwork;
            if (!net || !root.connecting)
                return;
            if (net.connected && net.state === BluetoothDeviceState.Connected)
                root.finishAttempt(true, "");
            else if (net.state === BluetoothDeviceState.Disconnected && !net.connected)
                root.finishAttempt(false, "Connection failed");
        }
    }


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
    WlrLayershell.namespace: "meridian-bt-panel"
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
        title: "Bluetooth"
        icon: "󰂯"
        maxHeight: root.height * 0.6

        // ------------------------------------------------ radio row
        Row {
            width: parent.width
            height: 32
            spacing: Theme.space2

            SectionTitle {
                id: btTitle
                text: "Radio"
                height: 32
                verticalAlignment: Text.AlignVCenter
            }

            Item {
                width: Math.max(0, parent.width - btTitle.implicitWidth
                                - btSwitch.width - scanButton.width
                                - parent.spacing * 3)
                height: 1
            }

            Switch {
                id: btSwitch
                y: 6
                checked: root.powered
                onToggled: root.powerToggleRequested()
            }

            PillButton {
                id: scanButton
                y: 2
                label: root.scanning ? "Scanning…" : "Scan"
                onClicked: root.scanToggleRequested()
            }
        }

        Divider { width: parent.width; verticalMargin: 0 }

        // ------------------------------------------------ empty states
        Text {
            width: parent.width
            visible: !root.adapterKnown
            horizontalAlignment: Text.AlignHCenter
            text: "No Bluetooth adapter"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Text {
            width: parent.width
            visible: root.adapterKnown && !root.powered
            horizontalAlignment: Text.AlignHCenter
            text: "Bluetooth is off"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Text {
            width: parent.width
            visible: root.adapterKnown && root.powered && root.devicesModel.length === 0
            horizontalAlignment: Text.AlignHCenter
            text: "No devices"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        // ------------------------------------------------ device list
        Repeater {
            model: root.devicesModel

            delegate: PanelRow {
                required property var modelData
                width: parent.width
                rowHeight: 52

                Column {
                    anchors.fill: parent
                    spacing: Theme.space1

                    Row {
                        width: parent.width
                        spacing: Theme.space2

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - btAction.width - parent.spacing)
                            text: modelData.name
                            color: modelData.connected ? Theme.accent : Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeBase
                            font.bold: modelData.connected
                            elide: Text.ElideRight
                        }

                        PillButton {
                            id: btAction
                            label: modelData.connected ? "Disconnect" : "Connect"
                            primary: modelData.connected
                            onClicked: root.activateDevice(modelData)
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: Theme.space2

                        Text {
                            text: "…" + String(modelData.address).slice(-8)
                            color: Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeSmall
                        }

                        Text {
                            text: modelData.connected ? "Connected" : (modelData.paired ? "Paired" : "New")
                            color: Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeSmall
                        }

                        Text {
                            visible: modelData.paired && !modelData.connected
                            text: "Forget"
                            color: btForgetMouse.containsMouse ? Theme.text : Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeSmall

                            MouseArea {
                                id: btForgetMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.forgetDevice(modelData)
                            }
                        }
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: root.connecting
            text: "Connecting…"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Text {
            width: parent.width
            visible: root.errorText !== ""
            text: root.errorText
            color: Theme.error
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
            wrapMode: Text.Wrap
            opacity: visible ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }
        }
    }
}
