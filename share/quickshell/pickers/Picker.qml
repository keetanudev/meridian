import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import ".."
import "../components"

// Phase 5 picker surface: one lazy PanelWindow for theme, wallpaper,
// cursor and bar selection.
//
// Preview/commit tiers (D14/M11):
//   preview  -> $XDG_RUNTIME_DIR/meridian/preview.json
//   commit   -> ~/.config/meridian/<mode>.state
//   cancel   -> delete preview.json, re-apply the committed state
// A crash mid-preview leaves the committed state file untouched.
//
// No BackgroundEffect/blurRegion (M3). Animations use the 4.5 motion
// tokens and collapse under MER_REDUCE_MOTION=1.
PanelWindow {
    id: root

    property string mode: "theme"
    property var rows: []
    property int selectedIndex: 0
    property string statusText: ""
    property bool statusError: false
    property bool hyprpaperAvailable: false
    property bool previewActive: false
    property bool themeCommittedInSession: false
    property string committedThemeName: "tokyonight"
    property var committedTokens: ({})
    property var palettes: []
    property var pendingCommit: null

    readonly property string home: Quickshell.env("HOME")
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")
    readonly property string stateDir: Quickshell.env("MERIDIAN_STATE_DIR") || (configHome + "/meridian")
    readonly property string runtimeBase: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string runtimeDir: Quickshell.env("MERIDIAN_RUNTIME_DIR")
                                          || (runtimeBase + "/meridian")
    readonly property string previewPath: runtimeDir + "/preview.json"
    readonly property string merBin: Quickshell.env("MER_BIN")
                                        || (Quickshell.shellDir + "/../../bin/mer")
    readonly property string modeTitle: mode === "theme" ? "Theme"
                                        : mode === "wallpaper" ? "Wallpaper"
                                        : mode === "cursor" ? "Cursor"
                                        : "Bar"

    function parseState(txt) {
        var out = {};
        var lines = String(txt || "").split("\n");
        for (var i = 0; i < lines.length; i++) {
            var eq = lines[i].indexOf("=");
            if (eq > 0)
                out[lines[i].slice(0, eq).trim()] = lines[i].slice(eq + 1).trim();
        }
        return out;
    }

    function loadPalettes() {
        try {
            var arr = JSON.parse(palettesFile.text());
            if (Array.isArray(arr) && arr.length > 0)
                return arr;
        } catch (e) {
        }
        return [{ name: "tokyonight", accent: "#7aa2f7", surface: "#1a1b26",
                  text: "#c0caf5", muted: "#565f89", radius: 10,
                  bg: "#16161e", surfaceAlt: "#24283b", surfaceElevated: "#2a2f45",
                  textDim: "#a9b1d6", accentText: "#16161e", error: "#f7768e",
                  success: "#9ece6a", warning: "#e0af68" }];
    }

    function paletteByName(name) {
        for (var i = 0; i < palettes.length; i++) {
            if (palettes[i].name === name)
                return palettes[i];
        }
        return null;
    }

    // Full token set carried by palettes.json / theme.state.
    readonly property var tokenKeys: ["accent", "surface", "text", "muted",
        "bg", "surfaceAlt", "surfaceElevated", "textDim", "accentText",
        "error", "success", "warning"]

    function tokensOf(palette) {
        if (!palette)
            return ({});
        var out = ({});
        for (var i = 0; i < tokenKeys.length; i++) {
            var k = tokenKeys[i];
            if (palette[k] !== undefined)
                out[k] = palette[k];
        }
        out.radius = palette.radius !== undefined ? palette.radius : 10;
        return out;
    }

    function tokensFromState(st) {
        var out = {};
        for (var k in st) {
            if (k === "name")
                continue;
            out[k] = (k === "radius") ? parseInt(st[k]) : st[k];
        }
        return out;
    }

    function setRows(arr) {
        rows = arr;
        if (selectedIndex >= rows.length)
            selectedIndex = Math.max(0, rows.length - 1);
    }

    function buildThemeRows() {
        var arr = [];
        for (var i = 0; i < palettes.length; i++) {
            var p = palettes[i];
            arr.push({ name: p.name, value: p.name,
                       detail: p.accent + "  " + p.surface,
                       committed: p.name === committedThemeName,
                       tokens: tokensOf(p) });
        }
        setRows(arr);
    }

    function applyCommittedTheme() {
        if (committedTokens && committedTokens.accent !== undefined)
            Theme.applyTokens(committedTokens);
        else
            Theme.resetTokens();
    }

    function removePreview() {
        rmProc.command = ["rm", "-f", previewPath];
        rmProc.running = true;
    }

    function cancelPreview() {
        if (!previewActive)
            return;
        removePreview();
        applyCommittedTheme();
        previewActive = false;
    }

    function openTheme() {
        palettes = loadPalettes();
        if (themeCommittedInSession) {
            applyCommittedTheme();
            buildThemeRows();
            for (var j = 0; j < rows.length; j++) {
                if (rows[j].name === committedThemeName) {
                    selectedIndex = j;
                    break;
                }
            }
            statusText = "Committed · " + committedThemeName;
            statusError = false;
            return;
        }
        var st = parseState(themeStateFile.text());
        committedThemeName = st.name || "tokyonight";
        if (st.accent !== undefined) {
            committedTokens = tokensFromState(st);
        } else {
            committedTokens = tokensOf(paletteByName("tokyonight"));
            Theme.resetTokens();
            committedTokens = ({});
        }
        applyCommittedTheme();
        buildThemeRows();
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].name === committedThemeName) {
                selectedIndex = i;
                break;
            }
        }
        statusText = committedThemeName === "tokyonight" && themeStateFile.text() === ""
                     ? "No committed theme · showing default" : "";
        statusError = false;
    }

    function previewTheme() {
        var row = rows[selectedIndex];
        if (!row)
            return;
        Theme.applyTokens(row.tokens);
        previewFile.setText(JSON.stringify(row.tokens));
        previewActive = true;
        statusText = "Preview · " + row.name;
        statusError = false;
    }

    function refreshWallpaper() {
        hyprpaperCheck.running = true;
    }

    function listWallpapers() {
        wallpaperLister.running = true;
    }

    function listCursors() {
        cursorLister.running = true;
    }

    function openBar() {
        setRows([{ name: "default", value: "default",
                   detail: "Only bar style installed", committed: true }]);
        selectedIndex = 0;
        statusText = "No other bar styles in v0.1";
        statusError = false;
    }

    function openMode(m) {
        if (m !== "theme" && m !== "wallpaper" && m !== "cursor" && m !== "bar")
            return;
        if (visible && mode === m) {
            // Rapid re-open while the exit animation runs: cancel it.
            if (closing)
                cancelClose();
            else
                cancelAndClose();
            return;
        }
        if (closing)
            cancelClose();
        if (visible)
            cancelPreview();
        mode = m;
        selectedIndex = 0;
        statusText = "";
        statusError = false;
        setRows([]);
        mkdirProc.running = true;

        if (m === "theme")
            openTheme();
        else if (m === "wallpaper")
            refreshWallpaper();
        else if (m === "cursor")
            listCursors();
        else
            openBar();

        visible = true;
    }

    function close() {
        requestClose();
    }

    function cancelAndClose(instant) {
        cancelPreview();
        requestClose(instant);
    }

    function ensureVisible() {
        var rowH = 40;
        var top = selectedIndex * rowH;
        var viewH = card.flickable ? card.flickable.height : 0;
        var y = card.flickable ? card.flickable.contentY : 0;
        if (top < y)
            card.flickable.contentY = top;
        else if (viewH > 0 && top + rowH > y + viewH)
            card.flickable.contentY = top + rowH - viewH;
    }

    function moveSelection(delta) {
        if (rows.length === 0)
            return;
        selectedIndex = (selectedIndex + delta + rows.length) % rows.length;
        ensureVisible();
        if (mode === "theme")
            previewTheme();
    }

    function activateRow(i) {
        if (i < 0 || i >= rows.length)
            return;
        selectedIndex = i;
        if (mode === "theme") {
            if (rows[i].name === committedThemeName && !previewActive)
                commit();
            else
                previewTheme();
        } else {
            commit();
        }
    }

    function commit() {
        var row = rows[selectedIndex];
        if (!row)
            return;
        if (mode === "wallpaper" && !hyprpaperAvailable) {
            statusText = "Unavailable · hyprpaper is not installed";
            statusError = true;
            return;
        }
        pendingCommit = ({ mode: mode, row: row });
        var base = ["env", "MER_NO_IPC=1", merBin];
        if (mode === "theme")
            commitProc.command = base.concat(["theme", row.name]);
        else if (mode === "wallpaper")
            commitProc.command = base.concat(["wallpaper", row.value]);
        else if (mode === "cursor")
            commitProc.command = base.concat(["cursor", row.value]);
        else
            commitProc.command = base.concat(["bar", row.value]);
        statusText = "Applying…";
        statusError = false;
        commitProc.running = true;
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
    WlrLayershell.namespace: "meridian-picker"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Shortcut {
        sequence: "Escape"
        enabled: root.visible
        onActivated: root.cancelAndClose()
    }
    Shortcut {
        sequence: "Up"
        enabled: root.visible
        onActivated: root.moveSelection(-1)
    }
    Shortcut {
        sequence: "Down"
        enabled: root.visible
        onActivated: root.moveSelection(1)
    }
    Shortcut {
        sequence: "Return"
        enabled: root.visible
        onActivated: root.commit()
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.cancelAndClose()
    }

    FileView {
        id: palettesFile
        path: Quickshell.shellDir + "/pickers/palettes.json"
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: themeStateFile
        path: root.stateDir + "/theme.state"
        blockLoading: true
        watchChanges: true
        printErrors: false
    }

    FileView {
        id: previewFile
        path: root.previewPath
        atomicWrites: true
        printErrors: false
    }

    Process {
        id: mkdirProc
        command: ["mkdir", "-p", root.stateDir, root.runtimeDir]
    }

    Process {
        id: rmProc
    }

    Process {
        id: hyprpaperCheck
        command: ["bash", "-c", "command -v \"${MER_HYRPRAPER:-hyprpaper}\" >/dev/null 2>&1"]
        onExited: function (code) {
            root.hyprpaperAvailable = code === 0;
            if (root.mode !== "wallpaper")
                return;
            if (root.hyprpaperAvailable) {
                root.listWallpapers();
            } else {
                root.setRows([]);
                root.statusText = "Unavailable · hyprpaper is not installed";
                root.statusError = true;
            }
        }
    }

    Process {
        id: wallpaperLister
        command: ["bash", "-c",
            "d=\"${MER_WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}\"; " +
            "if [ -d \"$d\" ]; then find \"$d\" -maxdepth 1 -type f " +
            "\\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \\) " +
            "-printf '%p\\n' | sort; fi"]
        stdout: StdioCollector { id: wallpaperOut }
        onExited: function (code) {
            var lines = wallpaperOut.text.split("\n");
            var arr = [];
            for (var i = 0; i < lines.length; i++) {
                if (lines[i] === "")
                    continue;
                var parts = lines[i].split("/");
                arr.push({ name: parts[parts.length - 1], value: lines[i],
                           detail: lines[i], committed: false });
            }
            root.setRows(arr);
            if (arr.length === 0) {
                root.statusText = "No wallpapers in " +
                    (Quickshell.env("MER_WALLPAPER_DIR") || (root.home + "/Pictures/Wallpapers"));
                root.statusError = false;
            } else {
                root.statusText = "Enter applies · Esc cancels";
                root.statusError = false;
            }
        }
    }

    Process {
        id: cursorLister
        command: ["bash", "-c",
            "d=\"${MER_ICONS_DIR:-/usr/share/icons}\"; " +
            "for c in \"$d\"/*/cursors; do [ -d \"$c\" ] && basename \"$(dirname \"$c\")\"; done | sort -u"]
        stdout: StdioCollector { id: cursorOut }
        onExited: function (code) {
            var lines = cursorOut.text.split("\n");
            var arr = [];
            for (var i = 0; i < lines.length; i++) {
                if (lines[i] === "")
                    continue;
                arr.push({ name: lines[i], value: lines[i],
                           detail: "Cursor theme", committed: false });
            }
            root.setRows(arr);
            root.statusText = arr.length === 0 ? "No cursor themes found"
                                              : "Enter applies · Esc cancels";
            root.statusError = false;
        }
    }

    Process {
        id: commitProc
        stdout: StdioCollector { id: commitOut }
        stderr: StdioCollector { id: commitErr }
        onExited: function (code) {
            if (code === 0) {
                if (root.pendingCommit && root.pendingCommit.mode === "theme") {
                    root.committedThemeName = root.pendingCommit.row.name;
                    root.committedTokens = root.pendingCommit.row.tokens;
                    root.previewActive = false;
                    root.themeCommittedInSession = true;
                    root.removePreview();
                    root.buildThemeRows();
                }
                root.statusText = "Applied";
                root.statusError = false;
                root.pendingCommit = null;
                root.close();
            } else {
                root.statusText = commitErr.text.trim() || ("Failed (exit " + code + ")");
                root.statusError = true;
                root.pendingCommit = null;
            }
        }
    }

    PanelCard {
        id: card
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.space2  // 8px below bar (layer anchor already clears its 24px exclusive zone)
        anchors.rightMargin: Theme.space2
        width: 360
        title: root.modeTitle
        maxHeight: Math.min(root.height * 0.6, 12 * 40 + 120)

        Repeater {
            model: root.rows

            delegate: PanelRow {
                id: rowItem
                required property var modelData
                required property int index

                width: parent.width
                rowHeight: 40
                selected: index === root.selectedIndex
                opacity: 0

                SequentialAnimation {
                    id: enterAnim
                    PauseAnimation { duration: Theme.reduceMotion ? 0 : Math.min(index, 5) * 15 }
                    NumberAnimation {
                        target: rowItem
                        property: "opacity"
                        to: 1
                        duration: Theme.motionBase
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveEnter
                    }
                }
                Component.onCompleted: enterAnim.start()

                Row {
                    anchors.fill: parent
                    spacing: Theme.space2

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - activeBadge.width - parent.spacing)

                        Text {
                            width: parent.width
                            text: modelData.name
                            color: rowItem.selected ? Theme.accent : Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeBase
                            font.bold: rowItem.selected
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: modelData.detail || ""
                            color: Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.typeSmall
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        id: activeBadge
                        anchors.verticalCenter: parent.verticalCenter
                        visible: modelData.committed === true
                        text: "active"
                        color: Theme.accent
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.typeSmall
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.activateRow(index)
                }
            }
        }

        Divider {
            width: parent.width
            verticalMargin: 0
        }

        Text {
            width: parent.width
            text: root.statusText
            color: root.statusError ? Theme.error : Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
            wrapMode: Text.Wrap
            opacity: text === "" ? 0 : 1

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.motionFast
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveEnter
                }
            }
        }

        Text {
            width: parent.width
            text: "↑↓ select · enter apply · esc cancel"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSmall
            opacity: 0.7
        }
    }
}
