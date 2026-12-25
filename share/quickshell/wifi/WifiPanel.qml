import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Networking
import ".."

// Wi-Fi dropdown panel (Phase 4a, restyled 4.5). Full-screen
// transparent backdrop (click-away closes) + card top-right under
// the bar. Data/actions are driven by Wifi.qml over the signals
// below; this file is presentational state only (selected network,
// password entry, connecting/error display). No polling timers:
// networks/connected/radio all come from Networking bindings.
// Styling-only pass: no IPC names, state machine or lazy split
// changed.
PanelWindow {
    id: root

    property var wifiDevice: null
    property var networksModel: wifiDevice ? wifiDevice.networks.values : []
    property bool radioOn: Networking.wifiEnabled
    property string connectedName: {
        var dev = root.wifiDevice;
        if (!dev)
            return "";
        var nets = dev.networks ? dev.networks.values : [];
        for (var i = 0; i < nets.length; i++) {
            if (nets[i].connected)
                return nets[i].name;
        }
        return "";
    }
    property var selectedNetwork: null
    property bool connecting: false
    property string errorText: ""
    property string connectingSsid: ""
    property var attemptNetwork: null
    property bool savedAttempt: false
    // One-shot per-attempt timeout (no polling). Overridable for tests.
    property int attemptTimeoutMs: 25000

    // Test/observability counters.
    property int connectCalls: 0
    property int connectPskCalls: 0
    property int ignoredClicks: 0

    signal disconnectRequested(var network)
    signal radioToggleRequested()
    signal refreshRequested()
    signal closeRequested()

    // Test/observability handle to the password input.
    property alias passwordField: passwordInput.textInput

    function networksList() {
        return root.wifiDevice && root.wifiDevice.networks ? root.wifiDevice.networks.values : [];
    }

    // Re-lookup by SSID: never hold a stale WifiNetwork across scan churn.
    function findNetwork(ssid) {
        var nets = networksList();
        for (var i = 0; i < nets.length; i++) {
            if (nets[i].name === ssid)
                return nets[i];
        }
        return null;
    }

    function isEnterprise(security) {
        return security === WifiSecurityType.Wpa2Eap
            || security === WifiSecurityType.WpaEap
            || security === WifiSecurityType.Leap
            || security === WifiSecurityType.Wpa3SuiteB192;
    }

    function needsPsk(security) {
        return security === WifiSecurityType.WpaPsk
            || security === WifiSecurityType.Wpa2Psk
            || security === WifiSecurityType.Sae;
    }

    function activateNetwork(network) {
        if (!network)
            return;
        if (network.connected) {
            disconnectRequested(network);
            return;
        }
        if (connecting) {
            ignoredClicks++;
            console.log("wifi-panel: ignoring click while connecting to " + connectingSsid);
            return;
        }
        errorText = "";
        var net = findNetwork(network.name) || network;
        if (net.security === WifiSecurityType.Unknown)
            console.log("wifi-panel: Unknown security for " + net.name + " (prompt-first)");
        if (isEnterprise(net.security)) {
            errorText = "Enterprise Wi-Fi unsupported in v0.1";
            return;
        }
        if (needsPsk(net.security) || net.security === WifiSecurityType.Unknown) {
            selectedNetwork = net;
            if (needsPsk(net.security) && net.known) {
                startAttempt(net, "", true);
            } else {
                passwordInput.textInput.forceActiveFocus();
            }
            return;
        }
        // Open, Owe, or other non-PSK, non-Unknown security: no PSK conversation.
        selectedNetwork = null;
        startAttempt(net, "", false);
    }

    function startAttempt(net, psk, isSaved) {
        attemptNetwork = net;
        connectingSsid = net.name;
        connecting = true;
        root.savedAttempt = isSaved;
        attemptTimer.restart();
        if (psk !== "") {
            connectPskCalls++;
            net.connectWithPsk(psk);
        } else {
            connectCalls++;
            net.connect();
        }
    }

    function submitPassword() {
        if (!selectedNetwork)
            return;
        if (connecting) {
            ignoredClicks++;
            console.log("wifi-panel: ignoring submit while connecting to " + connectingSsid);
            return;
        }
        var net = findNetwork(selectedNetwork.name) || selectedNetwork;
        var pw = passwordInput.textInput.text;
        if (pw === "")
            return;
        passwordInput.textInput.text = "";
        startAttempt(net, pw, false);
    }

    function finishAttempt(success, message) {
        attemptTimer.stop();
        var failedName = attemptNetwork ? attemptNetwork.name : connectingSsid;
        var attemptedNetwork = attemptNetwork;
        connecting = false;
        connectingSsid = "";
        attemptNetwork = null;
        root.savedAttempt = false;
        if (success) {
            errorText = "";
            selectedNetwork = null;
        } else {
            errorText = message;
            // Reopen the prompt for a retry on the same SSID.
            selectedNetwork = findNetwork(failedName) || attemptedNetwork || null;
            if (selectedNetwork)
                passwordInput.textInput.forceActiveFocus();
        }
    }

    function cancelAttempt() {
        finishAttempt(false, "");
        errorText = "";
        selectedNetwork = null;
    }

    Timer {
        id: attemptTimer
        interval: root.attemptTimeoutMs
        running: false
        repeat: false
        onTriggered: {
            if (root.connecting)
                root.finishAttempt(false, root.savedAttempt ? "Connection timed out — enter password" : "Connection timed out");
        }
    }

    Connections {
        target: root.attemptNetwork

        function onConnectionFailed(reason) {
            if (!root.connecting)
                return;
            var msg;
            if (root.savedAttempt && (reason === ConnectionFailReason.NoSecrets || reason === ConnectionFailReason.WifiAuthTimeout)) {
                msg = "Saved password failed — enter password";
            } else if (reason === ConnectionFailReason.NoSecrets || reason === ConnectionFailReason.WifiAuthTimeout) {
                msg = "Wrong password";
            } else {
                msg = "Connection failed (" + ConnectionFailReason.toString(reason) + ")";
            }
            console.log("wifi-panel: connection failed reason=" + ConnectionFailReason.toString(reason));
            root.finishAttempt(false, msg);
        }

        function onConnectedChanged() {
            var net = root.attemptNetwork;
            if (net && net.connected && root.connecting)
                root.finishAttempt(true, "");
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
    WlrLayershell.namespace: "meridian-wifi-panel"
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
        title: "Wi-Fi"
        icon: "󰖩"
        maxHeight: root.height * 0.6

        // ------------------------------------------------ radio row
        Row {
            width: parent.width
            height: 32
            spacing: Theme.space2

            SectionTitle {
                id: radioTitle
                text: "Radio"
                height: 32
                verticalAlignment: Text.AlignVCenter
            }

            Item {
                width: Math.max(0, parent.width - radioTitle.implicitWidth
                                - radioSwitch.width - refreshButton.width
                                - parent.spacing * 3)
                height: 1
            }

            Switch {
                id: radioSwitch
                y: 6
                checked: root.radioOn
                onToggled: root.radioToggleRequested()
            }

            PillButton {
                id: refreshButton
                y: 2
                label: "Refresh"
                onClicked: root.refreshRequested()
            }
        }

        Divider { width: parent.width; verticalMargin: 0 }

        // ------------------------------------------------ network list
        Column {
            width: parent.width
            spacing: Theme.space1
            visible: root.networksModel.length === 0

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                glyph: root.radioOn ? "󰤭" : "󰖩"
                size: 20
                tint: Theme.muted
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.radioOn ? "No networks found" : "Wi-Fi is off"
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.typeSmall
            }
        }

        Repeater {
            model: root.networksModel

            delegate: PanelRow {
                required property var modelData
                width: parent.width
                rowHeight: 40

                Row {
                    anchors.fill: parent
                    spacing: Theme.space2

                    Icon {
                        id: secIcon
                        anchors.verticalCenter: parent.verticalCenter
                        size: 14
                        glyph: modelData.connected ? "󰖩"
                               : (modelData.security === WifiSecurityType.Open ? "󰖩" : "󰌾")
                        tint: modelData.connected ? Theme.accent : Theme.muted
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - secIcon.width
                                        - actionButton.width
                                        - (forgetText.visible ? forgetText.width : 0)
                                        - parent.spacing * 3)
                        spacing: 1

                        Text {
                            width: parent.width
                            text: modelData.name
                            color: modelData.connected ? Theme.accent : Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeBase
                            font.bold: modelData.connected
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: (modelData.connected ? "Connected"
                                   : (modelData.known ? "Saved"
                                   : (modelData.security === WifiSecurityType.Open ? "Open" : "Secured")))
                                  + " · " + Math.round(modelData.signalStrength * 100) + "%"
                            color: Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeSmall
                            elide: Text.ElideRight
                        }
                    }

                    PillButton {
                        id: actionButton
                        anchors.verticalCenter: parent.verticalCenter
                        label: modelData.connected ? "Disconnect" : "Connect"
                        primary: modelData.connected
                        onClicked: root.activateNetwork(modelData)
                    }

                    Text {
                        id: forgetText
                        anchors.verticalCenter: parent.verticalCenter
                        visible: modelData.known
                        text: "Forget"
                        color: forgetMouse.containsMouse ? Theme.text : Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.typeSmall

                        MouseArea {
                            id: forgetMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: modelData.forget()
                        }
                    }
                }
            }
        }

        // ------------------------------------------------ password
        Divider {
            width: parent.width
            verticalMargin: 0
            visible: root.selectedNetwork !== null
        }

        Column {
            width: parent.width
            visible: root.selectedNetwork !== null
            spacing: Theme.space2

            Text {
                width: parent.width
                text: root.selectedNetwork ? ("Password for " + root.selectedNetwork.name) : ""
                color: Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.typeSmall
                elide: Text.ElideRight
            }

            Row {
                width: parent.width
                spacing: Theme.space2

                TextInputField {
                    id: passwordInput
                    width: Math.max(0, parent.width - connectButton.width
                                    - cancelButton.width - parent.spacing * 2)
                    placeholder: "Password"
                    echoMode: TextInput.Password
                    onAccepted: root.submitPassword()
                }

                PillButton {
                    id: connectButton
                    y: 2
                    label: "Connect"
                    primary: true
                    onClicked: root.submitPassword()
                }

                PillButton {
                    id: cancelButton
                    y: 2
                    label: "Cancel"
                    onClicked: root.cancelAttempt()
                }
            }
        }

        Text {
            width: parent.width
            visible: root.connecting
            text: root.savedAttempt ? "Connecting with saved password…" : "Connecting…"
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
