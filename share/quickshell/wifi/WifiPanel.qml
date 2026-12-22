import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Networking
import ".."

// Wi-Fi dropdown panel (Phase 4a). Full-screen transparent
// backdrop (click-away closes) + card top-right under the bar.
// Data/actions are driven by Wifi.qml over the signals below;
// this file is presentational state only (selected network,
// password entry, connecting/error display). No polling timers:
// networks/connected/radio all come from Networking bindings.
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
    property alias passwordField: passwordInput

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
                passwordInput.forceActiveFocus();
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
        var pw = passwordInput.text;
        if (pw === "")
            return;
        passwordInput.text = "";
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
                passwordInput.forceActiveFocus();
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

    Rectangle {
        id: card
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.barHeight + 8
        anchors.rightMargin: 8
        width: 320
        height: cardColumn.implicitHeight + 20
        radius: Theme.radius
        color: Theme.surfaceColor
        border.color: Theme.mutedColor
        border.width: 1

        Column {
            id: cardColumn
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            Row {
                width: parent.width
                spacing: 10

                Text {
                    text: "Wi-Fi"
                    color: Theme.textColor
                    font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                }

                Text {
                    text: root.radioOn ? "On" : "Off"
                    color: root.radioOn ? Theme.accentColor : Theme.mutedColor
                    font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                    font.pixelSize: Theme.fontSize
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.radioToggleRequested()
                    }
                }

                Text {
                    text: "Refresh"
                    color: Theme.mutedColor
                    font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                    font.pixelSize: Theme.fontSize
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.refreshRequested()
                    }
                }
            }

            Text {
                visible: root.networksModel.length === 0
                text: root.radioOn ? "No networks found" : "Wi-Fi is off"
                color: Theme.mutedColor
                font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                font.pixelSize: Theme.fontSize
            }

            Repeater {
                model: root.networksModel

                delegate: Row {
                    required property var modelData
                    width: parent.width
                    spacing: 8

                    Text {
                        text: (modelData.connected ? "● " : "") + modelData.name
                        color: modelData.connected ? Theme.accentColor : Theme.textColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                        font.bold: modelData.connected
                        elide: Text.ElideRight
                        width: 120
                    }

                    Text {
                        text: Math.round(modelData.signalStrength * 100) + "%"
                        color: Theme.mutedColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                    }

                    Text {
                        text: modelData.security === WifiSecurityType.Open ? "open" : "secured"
                        color: Theme.mutedColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                    }

                    Text {
                        text: modelData.connected ? "Disconnect" : "Connect"
                        color: Theme.accentColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.activateNetwork(modelData)
                        }
                    }

                    Text {
                        visible: modelData.known
                        text: "Forget"
                        color: Theme.mutedColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                        MouseArea {
                            anchors.fill: parent
                            onClicked: modelData.forget()
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: passwordRow.visible ? passwordRow.implicitHeight + 22 : 0
                visible: root.selectedNetwork !== null

                Column {
                    id: passwordRow
                    anchors.fill: parent
                    spacing: 4

                    Text {
                        text: root.selectedNetwork ? ("Password for " + root.selectedNetwork.name + ":") : ""
                        color: Theme.textColor
                        font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                        font.pixelSize: Theme.fontSize
                    }

                    Row {
                        spacing: 6

                        Rectangle {
                            width: 200
                            height: 24
                            radius: Theme.radius
                            color: Theme.surfaceColor
                            border.color: Theme.mutedColor
                            border.width: 1

                            TextInput {
                                id: passwordInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                echoMode: TextInput.Password
                                color: Theme.textColor
                                font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                                font.pixelSize: Theme.fontSize
                                onAccepted: root.submitPassword()
                            }
                        }

                        Text {
                            text: "Connect"
                            color: Theme.accentColor
                            font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                            font.pixelSize: Theme.fontSize
                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.submitPassword()
                            }
                        }

                        Text {
                            text: "Cancel"
                            color: Theme.mutedColor
                            font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                            font.pixelSize: Theme.fontSize
                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.cancelAttempt()
                            }
                        }
                    }
                }
            }

            Text {
                visible: root.connecting
                text: root.savedAttempt ? "Connecting with saved password..." : "Connecting..."
                color: Theme.mutedColor
                font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                font.pixelSize: Theme.fontSize
            }

            Text {
                visible: root.errorText !== ""
                width: parent.width
                text: root.errorText
                color: Theme.accentColor
                font.family: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
                font.pixelSize: Theme.fontSize
                wrapMode: Text.Wrap
            }
        }
    }
}
