import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Power watcher + panel coordination (Phase 4c). Eager: created
// at shell startup. Battery comes from sysfs via FileView
// watchChanges (event-driven, no polling); brightness/profiles
// via Process commands on panel open and after actions; volume
// binds to the Pipewire default sink (same source as the OSD).
// Panel surface is lazy. Failure-isolated (M16).
//
// Env overrides (tests/mocks, never touch live hardware):
//   MER_POWERSUPPLY_DIR     sysfs power_supply dir (default /sys/class/power_supply)
//   MER_BRIGHTNESSCTL       brightnessctl binary path/name
//   MER_POWERPROFILESCTL    powerprofilesctl binary path/name
//   MER_NO_POWER_PANEL=1    (handled in shell.qml) disables module
Item {
    id: root

    readonly property string psDir: Quickshell.env("MER_POWERSUPPLY_DIR") || "/sys/class/power_supply"
    readonly property string brightnessctlPath: Quickshell.env("MER_BRIGHTNESSCTL") || "brightnessctl"
    readonly property string powerprofilesctlPath: Quickshell.env("MER_POWERPROFILESCTL") || "powerprofilesctl"

    property int batteryPct: -1
    property string batteryStatus: ""
    property bool batteryPresent: false

    readonly property bool charging: batteryStatus === "Charging"
    readonly property string stateText: batteryPresent
        ? (batteryPct >= 0 ? batteryPct + "%" + (charging ? "+" : "") : "n/a")
        : "n/a"

    // Battery refresh: FileView.watchChanges does not reliably
    // deliver sysfs capacity updates on this QS build (verified:
    // widget stayed stale while sysfs advanced), so use a slow
    // 15s Process refresh as the documented fallback (R7). One
    // `cat` of both files per refresh.
    function refreshBattery() {
        batProc.running = true;
    }

    Process {
        id: batProc
        command: ["cat", root.psDir + "/BAT1/capacity", root.psDir + "/BAT1/status"]
        stdout: StdioCollector { id: batOut }
        onExited: function (code) {
            var lines = batOut.text.trim().split("\n");
            var cap = parseInt(lines[0]);
            root.batteryPresent = code === 0 && !isNaN(cap);
            root.batteryPct = isNaN(cap) ? -1 : cap;
            root.batteryStatus = lines.length > 1 ? lines[1].replace(/\s+$/, "") : "";
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        onTriggered: root.refreshBattery()
    }

    Component.onCompleted: {
        console.log("meridian-power: state=" + stateText);
        refreshBattery();
    }
    onStateTextChanged: console.log("meridian-power: state=" + stateText)

    // ------------------------------------------------------------- volume
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink ? sink.audio : null

    PwObjectTracker {
        objects: root.sink ? [root.sink] : []
    }

    // --------------------------------------------------------- brightness
    property int brightnessPct: -1
    property bool brightnessAvailable: false

    function refreshBrightness() {
        brightDone = false;
        brightWatchTimer.restart();
        brightProc.running = true;
    }

    property bool brightDone: true
    Timer {
        id: brightWatchTimer
        interval: 3000
        running: false
        repeat: false
        onTriggered: {
            if (!root.brightDone) {
                root.brightnessAvailable = false;
                console.log("meridian-power: brightness unavailable (start failed/timeout)");
            }
        }
    }

    Process {
        id: brightProc
        command: [root.brightnessctlPath, "-m"]
        stdout: StdioCollector { id: brightOut }
        onExited: function (code) {
            root.brightDone = true;
            if (code !== 0) {
                root.brightnessAvailable = false;
                console.log("meridian-power: brightness unavailable (rc=" + code + ")");
                return;
            }
            // format: device,type,current,percent%,max
            var parts = brightOut.text.trim().split("\n")[0].split(",");
            if (parts.length >= 4) {
                var pct = parseInt(parts[3]);
                root.brightnessPct = isNaN(pct) ? -1 : pct;
                root.brightnessAvailable = root.brightnessPct >= 0;
            } else {
                root.brightnessAvailable = false;
            }
        }
    }

    property int pendingBrightness: -1
    Process {
        id: brightSetProc
        command: [root.brightnessctlPath, "-q", "set", pendingBrightness + "%"]
        onExited: function (code) {
            if (code !== 0)
                console.log("meridian-power: brightness set failed rc=" + code);
            root.refreshBrightness();
        }
    }

    // ---------------------------------------------------------- profiles
    property var profilesList: []
    property string currentProfile: ""
    property bool profilesAvailable: false

    function refreshProfiles() {
        profileDone = false;
        profileWatchTimer.restart();
        profileListProc.running = true;
    }

    property bool profileDone: true
    Timer {
        id: profileWatchTimer
        interval: 3000
        running: false
        repeat: false
        onTriggered: {
            if (!root.profileDone) {
                root.profilesAvailable = false;
                root.profilesList = [];
                console.log("meridian-power: profiles unavailable (start failed/timeout)");
            }
        }
    }

    Process {
        id: profileListProc
        command: [root.powerprofilesctlPath, "list"]
        stdout: StdioCollector { id: profileListOut }
        onExited: function (code) {
            root.profileDone = true;
            if (code !== 0) {
                root.profilesAvailable = false;
                root.profilesList = [];
                console.log("meridian-power: profiles unavailable (rc=" + code + ")");
                return;
            }
            var names = [];
            var current = "";
            var lines = profileListOut.text.split("\n");
            for (var i = 0; i < lines.length; i++) {
                var m = lines[i].match(/^(\*?)\s*(performance|balanced|power-saver):/);
                if (m) {
                    names.push(m[2]);
                    if (m[1] === "*")
                        current = m[2];
                }
            }
            root.profilesList = names;
            root.profilesAvailable = names.length > 0;
            if (current !== "")
                root.currentProfile = current;
        }
    }

    Process {
        id: profileSetProc
        command: [root.powerprofilesctlPath, "set", root.pendingProfile]
        onExited: function (code) {
            if (code !== 0)
                console.log("meridian-power: profile set failed rc=" + code);
            root.refreshProfiles();
        }
    }
    property string pendingProfile: ""

    // ------------------------------------------------------------- panel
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
                refreshBrightness();
                refreshProfiles();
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

    Loader {
        id: panelLoader
        active: false
        sourceComponent: panelComponent

        onLoaded: {
            if (item) {
                item.batteryPct = Qt.binding(function () { return root.batteryPct; });
                item.batteryStatus = Qt.binding(function () { return root.batteryStatus; });
                item.batteryPresent = Qt.binding(function () { return root.batteryPresent; });
                item.profilesList = Qt.binding(function () { return root.profilesList; });
                item.currentProfile = Qt.binding(function () { return root.currentProfile; });
                item.profilesAvailable = Qt.binding(function () { return root.profilesAvailable; });
                item.brightnessPct = Qt.binding(function () { return root.brightnessPct; });
                item.brightnessAvailable = Qt.binding(function () { return root.brightnessAvailable; });
                item.volumeLevel = Qt.binding(function () { return root.audio ? root.audio.volume : 0; });
            }
        }
    }

    Component {
        id: panelComponent

        PowerPanel {
            onProfileRequested: function (name) {
                root.pendingProfile = name;
                profileSetProc.running = true;
            }
            onBrightnessRequested: function (pct) {
                root.pendingBrightness = pct;
                brightSetProc.running = true;
            }
            onVolumeRequested: function (level) {
                if (root.audio)
                    root.audio.volume = level;
            }
            onCloseRequested: root.hidePanel()
        }
    }

    IpcHandler {
        target: "meridian-power"

        function togglePanel(): string {
            root.togglePanel();
            return panelLoader.item && panelLoader.item.visible ? "open" : "closed";
        }

        function status(): string {
            return root.stateText;
        }

        function setProfile(name: string): string {
            root.pendingProfile = name;
            profileSetProc.running = true;
            return "requested:" + name;
        }

        function setBrightness(pct: int): string {
            root.pendingBrightness = pct;
            brightSetProc.running = true;
            return "requested:" + pct;
        }

        function setVolume(level: real): string {
            if (root.audio)
                root.audio.volume = level;
            return root.audio ? String(root.audio.volume) : "unavailable";
        }
    }
}
