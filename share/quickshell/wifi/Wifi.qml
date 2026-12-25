import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking

// Wi-Fi watcher + panel coordination (Phase 4a). Eager: created
// at shell startup so bar state is real from the first frame
// (all bindings are event-driven from NetworkManager signals —
// no polling timers anywhere). The panel surface is lazy
// (Loader active=false until first toggle; surface unmaps when
// closed). Failure-isolated: panel errors cannot blank the Bar.
Item {
    id: root

    readonly property var wifiDevice: {
        try {
            var devs = Networking.devices ? Networking.devices.values : [];
            for (var i = 0; i < devs.length; i++) {
                if (devs[i].type === DeviceType.Wifi)
                    return devs[i];
            }
        } catch (e) {
        }
        return null;
    }

    readonly property var connectedNetwork: {
        var dev = root.wifiDevice;
        if (!dev || !dev.networks)
            return null;
        var nets = dev.networks.values;
        for (var i = 0; i < nets.length; i++) {
            if (nets[i].connected)
                return nets[i];
        }
        return null;
    }

    readonly property bool wifiOn: Networking.wifiEnabled
    readonly property bool connected: connectedNetwork !== null
    readonly property string stateText: !root.wifiOn ? "WiFi Off"
        : (root.connectedNetwork ? root.connectedNetwork.name : (root.wifiDevice ? "WiFi" : "n/a"))

    function toggleRadio() {
        Networking.wifiEnabled = !Networking.wifiEnabled;
    }

    function refreshNetworks() {
        if (root.wifiDevice) {
            root.wifiDevice.scannerEnabled = false;
            root.wifiDevice.scannerEnabled = true;
        }
    }

    function togglePanel() {
        if (!panelLoader.active)
            panelLoader.active = true;
        if (panelLoader.item) {
            var it = panelLoader.item;
            if (it.visible && !it.closing) {
                if (it.requestClose)
                    it.requestClose();
                else
                    it.visible = false;
            } else {
                if (it.cancelClose)
                    it.cancelClose();
                it.visible = true;
                panelOpened();
            }
        }
    }

    signal panelOpened()

    function hidePanel(instant) {
        if (panelLoader.item) {
            if (panelLoader.item.requestClose)
                panelLoader.item.requestClose(instant);
            else
                panelLoader.item.visible = false;
        }
    }

    Component.onCompleted: console.log("meridian-wifi: state=" + stateText)

    onStateTextChanged: console.log("meridian-wifi: state=" + stateText)

    Loader {
        id: panelLoader
        active: false
        sourceComponent: panelComponent

        onLoaded: {
            if (item)
                item.wifiDevice = Qt.binding(function () { return root.wifiDevice; });
        }
    }

    Component {
        id: panelComponent

        WifiPanel {
            onDisconnectRequested: function (network) {
                network.disconnect();
            }
            onRadioToggleRequested: root.toggleRadio()
            onRefreshRequested: root.refreshNetworks()
            onCloseRequested: root.hidePanel()
        }
    }

    IpcHandler {
        target: "meridian-wifi"

        function togglePanel(): string {
            root.togglePanel();
            return panelLoader.item && panelLoader.item.visible ? "open" : "closed";
        }

        function toggleRadio(): string {
            root.toggleRadio();
            return Networking.wifiEnabled ? "on" : "off";
        }

        function status(): string {
            return root.stateText;
        }
    }
}
