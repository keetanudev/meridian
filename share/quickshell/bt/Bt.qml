import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth

// Bluetooth watcher + panel coordination (Phase 4b). Eager:
// created at shell startup so bar state is real once the native
// service populates (event-driven bindings; no polling in native
// mode). If MER_BTCTL=<path> is set, a bluetoothctl backend is
// used instead (mock/tests; the only mode with a slow 15s
// fallback refresh timer, because a mock/script cannot emit
// D-Bus signals). Panel surface is lazy (Loader, unmaps closed).
// Failure-isolated: panel errors cannot blank the Bar (M16).
Item {
    id: root

    property string btctlPath: Quickshell.env("MER_BTCTL") || ""
    readonly property bool useBtctl: btctlPath !== ""

    // ---- native state -------------------------------------------------
    readonly property var adapter: useBtctl ? null : Bluetooth.defaultAdapter

    readonly property var nativeDevices: {
        var out = [];
        try {
            var devs = Bluetooth.devices ? Bluetooth.devices.values : [];
            for (var i = 0; i < devs.length; i++) {
                var d = devs[i];
                out.push({
                    address: d.address,
                    name: d.name && d.name !== "" ? d.name : (d.deviceName && d.deviceName !== "" ? d.deviceName : d.address),
                    connected: !!d.connected,
                    paired: !!d.paired
                });
            }
        } catch (e) {
        }
        return out;
    }

    readonly property var connectedNative: {
        var list = root.nativeDevices;
        for (var i = 0; i < list.length; i++) {
            if (list[i].connected)
                return list[i];
        }
        return null;
    }

    // ---- btctl backend state ------------------------------------------
    property var btctlDevices: []
    property bool btctlPowered: false
    property bool btctlKnown: false
    property bool btctlScanning: false
    property string pendingActionAddr: ""

    readonly property var devicesList: useBtctl ? btctlDevices : nativeDevices
    readonly property bool powered: useBtctl ? btctlPowered : (adapter ? adapter.enabled : false)
    readonly property bool adapterKnown: useBtctl ? btctlKnown : (adapter !== null)
    readonly property bool scanning: useBtctl ? btctlScanning : (adapter ? adapter.discovering : false)

    readonly property var connectedDevice: {
        var list = root.devicesList;
        for (var i = 0; i < list.length; i++) {
            if (list[i].connected)
                return list[i];
        }
        return null;
    }

    readonly property string stateText: !adapterKnown ? "n/a"
        : (!powered ? "Off"
            : (connectedDevice ? connectedDevice.name.slice(0, 10) : "BT"))

    function toggleRadio() {
        if (useBtctl) {
            actionKind = "power";
            actionProc.command = [btctlPath, "power", btctlPowered ? "off" : "on"];
            actionProc.running = true;
        } else if (adapter) {
            if (adapter.enabled) {
                adapter.enabled = false;
            } else {
                // BlueZ cannot power on while rfkill soft-blocked
                // ("Cannot enable adapter because it is blocked by
                // rfkill"). The user session can unblock via
                // /dev/rfkill (logind ACL); do that first, then
                // enable the adapter when it completes.
                rfkillProc.running = true;
            }
        }
    }

    Process {
        id: rfkillProc
        command: ["rfkill", "unblock", "bluetooth"]
        onExited: function (code) {
            console.log("meridian-bt: rfkill unblock rc=" + code);
            if (root.adapter)
                root.adapter.enabled = true;
        }
    }

    function refreshNetworks() {
        if (useBtctl)
            btctlRefresh();
    }

    function toggleScan() {
        if (useBtctl) {
            actionKind = "scan";
            actionProc.command = [btctlPath, "scan", btctlScanning ? "off" : "on"];
            actionProc.running = true;
        } else if (adapter) {
            adapter.discovering = !adapter.discovering;
            if (adapter.discovering)
                scanTimer.restart();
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
        if (useBtctl && panelLoader.item && panelLoader.item.visible && !panelLoader.item.closing)
            btctlRefresh();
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

    Component.onCompleted: {
        console.log("meridian-bt: state=" + stateText + " backend=" + (useBtctl ? "btctl" : "native"));
        if (useBtctl)
            btctlRefresh();
    }
    onStateTextChanged: console.log("meridian-bt: state=" + stateText)

    // One-shot scan auto-off (~10s), both backends. Not polling.
    Timer {
        id: scanTimer
        interval: 10000
        running: false
        repeat: false
        onTriggered: {
            if (root.useBtctl) {
                if (root.btctlScanning) {
                    root.actionKind = "scan";
                    root.actionProc.command = [root.btctlPath, "scan", "off"];
                    root.actionProc.running = true;
                }
            } else if (root.adapter) {
                root.adapter.discovering = false;
            }
        }
    }

    // Native attempt completion is handled inside BtPanel via its
    // own Connections on attemptNetwork (same pattern as Wi-Fi).

    Loader {
        id: panelLoader
        active: false
        sourceComponent: panelComponent

        onLoaded: {
            if (item) {
                item.devicesModel = Qt.binding(function () { return root.devicesList; });
                item.powered = Qt.binding(function () { return root.powered; });
                item.adapterKnown = Qt.binding(function () { return root.adapterKnown; });
                item.scanning = Qt.binding(function () { return root.scanning; });
            }
        }
    }

    Component {
        id: panelComponent

        BtPanel {
            onConnectRequested: function (address) {
                root.startConnect(address);
            }
            onDisconnectRequested: function (address) {
                root.startDisconnect(address);
            }
            onForgetRequested: function (address) {
                root.startForget(address);
            }
            onPowerToggleRequested: root.toggleRadio()
            onScanToggleRequested: root.toggleScan()
            onCloseRequested: root.hidePanel()
        }
    }

    function startConnect(address) {
        if (useBtctl) {
            pendingActionAddr = address;
            actionKind = "connect";
            actionProc.command = [btctlPath, "connect", address];
            actionProc.running = true;
            return;
        }
        var devs = Bluetooth.devices ? Bluetooth.devices.values : [];
        for (var i = 0; i < devs.length; i++) {
            if (devs[i].address === address) {
                devs[i].connect();
                return;
            }
        }
        if (panelLoader.item)
            panelLoader.item.finishAttempt(false, "Device not found");
    }

    function startForget(address) {
        if (useBtctl) {
            pendingActionAddr = address;
            actionKind = "forget";
            actionProc.command = [btctlPath, "remove", address];
            actionProc.running = true;
            return;
        }
        var devs = Bluetooth.devices ? Bluetooth.devices.values : [];
        for (var i = 0; i < devs.length; i++) {
            if (devs[i].address === address)
                devs[i].forget();
        }
        if (panelLoader.item)
            panelLoader.item.finishAttempt(true, "");
    }

    function startDisconnect(address) {
        if (useBtctl) {
            pendingActionAddr = address;
            actionKind = "disconnect";
            actionProc.command = [btctlPath, "disconnect", address];
            actionProc.running = true;
            return;
        }
        var devs = Bluetooth.devices ? Bluetooth.devices.values : [];
        for (var i = 0; i < devs.length; i++) {
            if (devs[i].address === address)
                devs[i].disconnect();
        }
    }

    // ---- btctl backend (MER_BTCTL set; tests/mock) ---------------------
    function btctlRefresh() {
        if (!useBtctl)
            return;
        showProc.running = true;
    }

    Process {
        id: showProc
        command: [root.btctlPath, "show"]
        stdout: StdioCollector { id: showOut }
        onExited: function (code) {
            root.btctlKnown = true;
            root.btctlPowered = showOut.text.indexOf("Powered: yes") >= 0;
            devicesProc.running = true;
        }
    }

    Process {
        id: devicesProc
        command: [root.btctlPath, "devices"]
        stdout: StdioCollector { id: devicesOut }
        property var parsed: []
        onExited: function (code) {
            parsed = [];
            var lines = devicesOut.text.split("\n");
            for (var i = 0; i < lines.length; i++) {
                var parts = lines[i].split(/\s+/);
                if (parts.length >= 3 && parts[0] === "Device") {
                    parsed.push({ address: parts[1], name: parts.slice(2).join(" "),
                                  connected: false, paired: false });
                }
            }
            pairedProc.running = true;
        }
    }

    Process {
        id: pairedProc
        command: [root.btctlPath, "devices", "Paired"]
        stdout: StdioCollector { id: pairedOut }
        onExited: function (code) {
            var paired = {};
            var plines = pairedOut.text.split("\n");
            for (var i = 0; i < plines.length; i++) {
                var pp = plines[i].split(/\s+/);
                if (pp.length >= 2 && pp[0] === "Device")
                    paired[pp[1]] = true;
            }
            for (var j = 0; j < devicesProc.parsed.length; j++) {
                if (paired[devicesProc.parsed[j].address])
                    devicesProc.parsed[j].paired = true;
            }
            connectedProc.running = true;
        }
    }

    Process {
        id: connectedProc
        command: [root.btctlPath, "devices", "Connected"]
        stdout: StdioCollector { id: connectedOut }
        onExited: function (code) {
            var conn = {};
            var clines = connectedOut.text.split("\n");
            for (var i = 0; i < clines.length; i++) {
                var cp = clines[i].split(/\s+/);
                if (cp.length >= 2 && cp[0] === "Device")
                    conn[cp[1]] = true;
            }
            for (var j = 0; j < devicesProc.parsed.length; j++) {
                if (conn[devicesProc.parsed[j].address])
                    devicesProc.parsed[j].connected = true;
            }
            root.btctlDevices = devicesProc.parsed;
            console.log("meridian-bt: btctl refresh powered=" + root.btctlPowered
                + " devices=" + devicesProc.parsed.length);
        }
    }

    property string actionKind: ""
    Process {
        id: actionProc
        stdout: StdioCollector { id: actionOut }
        onExited: function (code) {
            var kind = root.actionKind;
            root.actionKind = "";
            if (kind === "scan") {
                var wantOff = actionOut.text.indexOf("off") >= 0 || code !== 0;
                // scan on/off state is set by the command direction;
                // refresh() below reflects adapter state from show.
                root.btctlScanning = !root.btctlScanning && code === 0;
                if (root.btctlScanning)
                    scanTimer.restart();
                root.btctlRefresh();
                return;
            }
            if (kind === "power") {
                root.btctlRefresh();
                return;
            }
            root.btctlRefresh();
            if (kind === "connect") {
                var found = null;
                for (var i = 0; i < root.btctlDevices.length; i++) {
                    if (root.btctlDevices[i].address === root.pendingActionAddr)
                        found = root.btctlDevices[i];
                }
                if (panelLoader.item) {
                    if (code === 0 && found && found.connected)
                        panelLoader.item.finishAttempt(true, "");
                    else if (code === 0)
                        panelLoader.item.finishAttempt(false, "Connection failed");
                    else
                        panelLoader.item.finishAttempt(false, "Connection failed (" + code + ")");
                }
            } else if (kind === "disconnect") {
                if (panelLoader.item)
                    panelLoader.item.finishAttempt(true, "");
            }
        }
    }

    // Documented fallback ONLY for MER_BTCTL mode (a script/mock
    // cannot emit D-Bus signals): slow 15s refresh. Native mode
    // never runs this timer.
    Timer {
        interval: 15000
        running: root.useBtctl
        repeat: true
        onTriggered: root.btctlRefresh()
    }

    IpcHandler {
        target: "meridian-bt"

        function togglePanel(): string {
            root.togglePanel();
            return panelLoader.item && panelLoader.item.visible ? "open" : "closed";
        }

        function togglePower(): string {
            root.toggleRadio();
            return root.powered ? "on" : "off";
        }

        function status(): string {
            return root.stateText;
        }
    }
}
