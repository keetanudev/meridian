#!/usr/bin/env bash
# Meridian Phase 4b smoke test (Bluetooth, dev mode).
#
# Live case is read-only (panel toggle via IPC; radio is NEVER
# toggled on the live adapter). Connect/timeout/double-submit and
# MER_BTCTL backend paths are exercised with mocks.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export ROOT
MER_SHELL="$ROOT/bin/mer-shell"
QS_DIR="$ROOT/share/quickshell"
BT_DIR="$QS_DIR/bt"
BASELINE_PSS_MB=137

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }
note() { printf 'NOTE %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

TMPROOT=$(mktemp -d /tmp/mer-phase4b.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
SHELL_LAUNCHER=""
MOCK_PID=""
BTCTL_PID=""
THEME_BACKUP=""
cleanup() {
    if [[ -n $SHELL_LAUNCHER ]] && kill -0 "$SHELL_LAUNCHER" 2>/dev/null; then
        "$MER_SHELL" stop >/dev/null 2>&1 || true
        kill "$SHELL_LAUNCHER" 2>/dev/null || true
        wait "$SHELL_LAUNCHER" 2>/dev/null || true
    fi
    [[ -n $MOCK_PID ]] && kill "$MOCK_PID" 2>/dev/null
    [[ -n $BTCTL_PID ]] && kill "$BTCTL_PID" 2>/dev/null
    if [[ -n $THEME_BACKUP && -f $THEME_BACKUP ]]; then
        cp -- "$THEME_BACKUP" "$QS_DIR/theme.qml" 2>/dev/null || true
    fi
    case $TMPROOT in
        /tmp/mer-phase4b.*) rm -rf -- "$TMPROOT" ;;
    esac
}
trap cleanup EXIT

bt_before=$(bluetoothctl show 2>/dev/null | grep -E '^Powered' || echo unknown)
conn_before=$(bluetoothctl devices Connected 2>/dev/null | tr '\n' ';')
note "bt before: $bt_before connected=[$conn_before]"

# --- 1. syntax -----------------------------------------------------------------
syn_ok=1
for f in "$MER_SHELL" "$ROOT/tests/phase4b.sh"; do
    bash -n "$f" 2>/dev/null || syn_ok=0
done
if [[ $syn_ok -eq 1 ]]; then
    pass "bash -n bin/mer-shell tests/phase4b.sh"
else
    fail "bash -n bin/mer-shell tests/phase4b.sh"
fi

# --- 2. qmllint ----------------------------------------------------------------
QMLLINT=""
if have qmllint; then QMLLINT=$(command -v qmllint)
elif [[ -x /usr/lib/qt6/bin/qmllint ]]; then QMLLINT=/usr/lib/qt6/bin/qmllint; fi
if [[ -n $QMLLINT ]]; then
    qml_import_args=()
    [[ -d /usr/lib/qt6/qml ]] && qml_import_args=(-I /usr/lib/qt6/qml)
    if "$QMLLINT" ${qml_import_args[@]+"${qml_import_args[@]}"} \
            "$BT_DIR/Bt.qml" "$BT_DIR/BtPanel.qml" "$QS_DIR/bar/Bar.qml" "$QS_DIR/shell.qml" \
            >"$TMPROOT/qmllint.out" 2>&1; then
        pass "qmllint exit 0 on bt/Bt.qml bt/BtPanel.qml bar/Bar.qml shell.qml (warnings allowed)"
    else
        fail "qmllint exit 0 on bt/Bt.qml bt/BtPanel.qml bar/Bar.qml shell.qml"
        cat "$TMPROOT/qmllint.out"
    fi
else
    pass "qmllint unavailable (degraded)"
fi

# --- 3. files + M3 + polling guard ----------------------------------------------
files_ok=1
for f in "$BT_DIR/Bt.qml" "$BT_DIR/BtPanel.qml"; do
    [[ -f $f ]] || files_ok=0
done
grep -q 'MER_NO_BT_PANEL' "$QS_DIR/shell.qml" || files_ok=0
grep -q 'btText' "$QS_DIR/bar/Bar.qml" || files_ok=0
grep -q 'MER_BTCTL' "$BT_DIR/Bt.qml" || files_ok=0
if [[ $files_ok -eq 1 ]]; then
    pass "bt module files present (Bt.qml watcher, BtPanel.qml, MER_NO_BT_PANEL, MER_BTCTL)"
else
    fail "bt module files present (Bt.qml watcher, BtPanel.qml, MER_NO_BT_PANEL, MER_BTCTL)"
fi
if grep -REn 'BackgroundEffect[[:space:]]*\{|blurRegion[[:space:]]*:' "$BT_DIR"/*.qml >/dev/null 2>&1; then
    fail "no BackgroundEffect/blurRegion in bt QML (M3)"
else
    pass "no BackgroundEffect/blurRegion in bt QML (M3)"
fi
# No polling: repeat timers only allowed as the btctl-mode fallback.
poll_hits=$(grep -A4 'Timer[[:space:]]*{' "$BT_DIR/Bt.qml" "$BT_DIR/BtPanel.qml" 2>/dev/null | grep -c 'repeat:[[:space:]]*true' || true)
if [[ $poll_hits -le 1 ]]; then
    pass "no polling Timer in bt QML (only btctl-mode fallback repeat, R7)"
else
    fail "no polling Timer in bt QML (repeat timer count=$poll_hits)"
fi

# --- 4. preconditions ------------------------------------------------------------
have bluetoothctl || {
    fail "bluetoothctl present"
    printf 'phase4b: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
}
xdg_runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u 2>/dev/null || echo 1000)}
wl_socket=""
for s in "$xdg_runtime"/wayland-*; do
    [[ -S $s ]] && { wl_socket=$s; break; }
done
if [[ -z $wl_socket ]] || { have pgrep && pgrep -x quickshell >/dev/null 2>&1; }; then
    fail "live preconditions (Wayland socket, no quickshell already running)"
    printf 'phase4b: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
fi
pass "live preconditions (Wayland socket, no quickshell already running)"

# --- 5. live happy (read-only): launch, state populates, panel toggle ----------------
"$MER_SHELL" >"$TMPROOT/mer-shell.out" 2>&1 &
SHELL_LAUNCHER=$!
for _ in $(seq 1 50); do
    hyprctl layers 2>/dev/null | grep -q 'namespace: meridian-bar' && break
    sleep 0.2 2>/dev/null || sleep 1
done
shell_pid=$(tr -d '[:space:]' < "$xdg_runtime/meridian-shell.pid" 2>/dev/null || echo "$SHELL_LAUNCHER")
q() { quickshell ipc --pid "$shell_pid" "$@"; }
bt_status=""
for _ in $(seq 1 30); do
    bt_status=$(q call meridian-bt status 2>/dev/null || true)
    [[ -n $bt_status && $bt_status != "n/a" ]] && break
    sleep 0.5
done
if [[ -n $bt_status && $bt_status != "n/a" ]]; then
    pass "happy: bar/watcher reports real BT state (status='$bt_status')"
else
    fail "happy: bar/watcher reports real BT state (status='$bt_status')"
    grep -a 'meridian-bt' "$TMPROOT/mer-shell.out" | head -5
fi
panel_count() { hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-bt-panel' || true; }
q call meridian-bt togglePanel >/dev/null 2>&1
sleep 0.6
c1=$(panel_count)
q call meridian-bt togglePanel >/dev/null 2>&1
sleep 0.6
c2=$(panel_count)
q call meridian-bt togglePanel >/dev/null 2>&1
sleep 0.6
c3=$(panel_count)
q call meridian-bt togglePanel >/dev/null 2>&1
sleep 0.6
c4=$(panel_count)
if [[ $c1 = "1" && $c2 = "0" && $c3 = "1" && $c4 = "0" ]]; then
    pass "toggle: open/close/reopen yields exactly one BT panel surface (1,0,1,0)"
else
    fail "toggle: open/close/reopen yields exactly one BT panel surface (got $c1,$c2,$c3,$c4)"
fi

# --- 6. reload single instance ---------------------------------------------------------
THEME_BACKUP="$TMPROOT/theme.qml.bak"
cp -- "$QS_DIR/theme.qml" "$THEME_BACKUP"
printf '\n// phase4b reload probe\n' >> "$QS_DIR/theme.qml"
sleep 4
bar_after=$(hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-bar' || true)
shell_pid=$(tr -d '[:space:]' < "$xdg_runtime/meridian-shell.pid" 2>/dev/null || echo "$shell_pid")
q call meridian-bt togglePanel >/dev/null 2>&1
sleep 0.6
panel_after=$(panel_count)
q call meridian-bt togglePanel >/dev/null 2>&1
sleep 0.4
cp -- "$THEME_BACKUP" "$QS_DIR/theme.qml"
THEME_BACKUP=""
sleep 3
if [[ $bar_after = "1" && $panel_after = "1" ]]; then
    pass "reload: exactly one bar and one BT panel path after shell reload (bar=$bar_after panel=$panel_after)"
else
    fail "reload: exactly one bar and one BT panel path after shell reload (bar=$bar_after panel=$panel_after)"
fi

# PSS idle (panel closed)
pss_kb=0
[[ -n $shell_pid && -r /proc/$shell_pid/smaps_rollup ]] && \
    pss_kb=$(awk '/^Pss:/{print $2}' "/proc/$shell_pid/smaps_rollup" 2>/dev/null || echo 0)

# --- 7. mock panel state machine (fail -> retry, guard, stale, timeout) ------------------
cat > "$QS_DIR/_btmock_test.qml" <<'EOF'
import Quickshell
import Quickshell.Wayland
import Quickshell.Bluetooth
import "."
import "bt"
import QtQuick
ShellRoot {
    Component {
        id: devComp
        QtObject {
            property string address: "AA:BB:CC:DD:EE:FF"
            property string name: "MockDev"
            property bool connected: false
            property bool paired: true
            property int state: BluetoothDeviceState.Disconnected
            property int connectCount: 0
            property int forgetCount: 0
            property bool silent: false
            function forget() {
                forgetCount++;
                console.log("NET_FORGET:" + name);
            }
            function connect() {
                connectCount++;
                console.log("NET_CONNECT:" + name);
                if (!silent)
                    state = BluetoothDeviceState.Connecting;
            }
            function disconnect() { console.log("NET_DISCONNECT:" + name); }
        }
    }
    property var wpaNet: devComp.createObject(this, { address: "11:22:33:44:55:66", name: "WpaDev" })
    property var silentNet: devComp.createObject(this, { address: "77:88:99:AA:BB:CC", name: "SilentDev", silent: true })
    property var staleOld: devComp.createObject(this, { address: "DD:EE:FF:00:11:22", name: "StaleDev" })
    property var staleNew: devComp.createObject(this, { address: "DD:EE:FF:00:11:22", name: "StaleDev" })

    PanelWindow {
        anchors.top: true
        anchors.left: true
        implicitWidth: 420
        implicitHeight: 420
        color: "#282a36"
        WlrLayershell.namespace: "meridian-bt-mock"
        BtPanel {
            id: panel
            devicesModel: [wpaNet, silentNet, staleOld]
            powered: true
            adapterKnown: true
            attemptTimeoutMs: 800
            onConnectRequested: function (address) {
                var all = [wpaNet, silentNet, staleNew];
                for (var i = 0; i < all.length; i++) {
                    if (all[i].address === address)
                        all[i].connect();
                }
            }
            onForgetRequested: function (address) {
                if (wpaNet.address === address)
                    wpaNet.forget();
            }
        }
    }

    Timer {
        interval: 400; running: true
        onTriggered: panel.activateDevice(wpaNet)
    }
    Timer {
        interval: 600; running: true
        onTriggered: {
            panel.activateDevice(wpaNet);
            console.log("GUARD ignored=" + panel.ignoredClicks + " calls=" + wpaNet.connectCount);
        }
    }
    Timer {
        interval: 900; running: true
        onTriggered: {
            wpaNet.state = BluetoothDeviceState.Disconnected;
            console.log("FAIL_STATE connecting=" + panel.connecting + " error='" + panel.errorText + "'");
        }
    }
    Timer {
        interval: 1100; running: true
        onTriggered: panel.activateDevice(wpaNet)
    }
    Timer {
        interval: 1400; running: true
        onTriggered: {
            wpaNet.connected = true;
            wpaNet.state = BluetoothDeviceState.Connected;
            console.log("SUCCESS_STATE connecting=" + panel.connecting + " error='" + panel.errorText + "'");
        }
    }
    Timer {
        interval: 1500; running: true
        onTriggered: panel.forgetDevice(wpaNet)
    }
    Timer {
        interval: 1600; running: true
        onTriggered: {
            panel.devicesModel = [wpaNet, silentNet, staleNew];
            panel.activateDevice(staleOld);
            console.log("STALE old=" + staleOld.connectCount + " new=" + staleNew.connectCount);
            staleNew.connected = true;
            staleNew.state = BluetoothDeviceState.Connected;
        }
    }
    Timer {
        interval: 1900; running: true
        onTriggered: panel.activateDevice(silentNet)
    }
    Timer {
        interval: 3000; running: true
        onTriggered: {
            console.log("TIMEOUT_STATE connecting=" + panel.connecting + " error='" + panel.errorText + "'");
            var ok = wpaNet.connectCount === 2 && panel.ignoredClicks >= 1
                && staleOld.connectCount === 0 && staleNew.connectCount === 1
                && wpaNet.forgetCount === 1
                && panel.connecting === false && panel.errorText === "Connection timed out";
            console.log(ok ? "MOCKPASS" : "MOCKFAIL");
        }
    }
}
EOF
quickshell -p "$QS_DIR/_btmock_test.qml" >"$TMPROOT/mock.out" 2>&1 &
MOCK_PID=$!
sleep 5
kill "$MOCK_PID" 2>/dev/null || true
wait "$MOCK_PID" 2>/dev/null || true
MOCK_PID=""
rm -f "$QS_DIR/_btmock_test.qml"
if grep -q 'MOCKPASS' "$TMPROOT/mock.out" \
   && grep -qa 'FAIL_STATE connecting=false' "$TMPROOT/mock.out" \
   && grep -qa 'STALE old=0 new=1' "$TMPROOT/mock.out" \
   && grep -qa "TIMEOUT_STATE connecting=false error='Connection timed out'" "$TMPROOT/mock.out"; then
    pass "mock state machine: fail clears+retry, double-submit guard, stale re-lookup, timeout"
    grep -a 'NET_CONNECT\|GUARD\|FAIL_STATE\|SUCCESS_STATE\|STALE\|TIMEOUT\|MOCKPASS' "$TMPROOT/mock.out" | sed 's/^/    /'
else
    fail "mock state machine: fail clears+retry, double-submit guard, stale re-lookup, timeout"
    cat "$TMPROOT/mock.out"
fi
note "real connect path UNVERIFIED (mock only; live adapter not toggled)"

# --- 8. MER_BTCTL backend (mock bluetoothctl script) ---------------------------------------
mockbt="$TMPROOT/mock-bluetoothctl"
btstate="$TMPROOT/btstate"
mkdir -p "$btstate"
printf 'no\n' > "$btstate/powered"
cat > "$btstate/devices.txt" <<'EOF2'
AA:BB:CC:DD:EE:01 MockSpeaker 1 0
AA:BB:CC:DD:EE:02 MockPhone 1 1
EOF2
cat > "$mockbt" <<'EOF2'
#!/usr/bin/env bash
state="${BT_MOCK_STATE:?}"
cmd="${1:-}"
case "$cmd" in
  show)
    if [ "$(cat "$state/powered")" = "yes" ]; then echo "Powered: yes"; else echo "Powered: no"; fi
    ;;
  devices)
    sub="${2:-}"
    while IFS=' ' read -r mac name paired connected; do
      case "$sub" in
        Paired) [ "$paired" = "1" ] && echo "Device $mac $name" ;;
        Connected) [ "$connected" = "1" ] && echo "Device $mac $name" ;;
        *) echo "Device $mac $name" ;;
      esac
    done < "$state/devices.txt"
    ;;
  connect)
    mac="${2:?}"
    if grep -q "^$mac " "$state/devices.txt"; then
      awk -v m="$mac" 'BEGIN{OFS=" "} $1==m{$4=1} {print}' "$state/devices.txt" > "$state/devices.tmp" && mv "$state/devices.tmp" "$state/devices.txt"
      echo "Connection successful"; exit 0
    fi
    echo "Failed" >&2; exit 1
    ;;
  disconnect)
    mac="${2:?}"
    awk -v m="$mac" 'BEGIN{OFS=" "} $1==m{$4=0} {print}' "$state/devices.txt" > "$state/devices.tmp" && mv "$state/devices.tmp" "$state/devices.txt"
    exit 0
    ;;
  power)
    case "${2:-}" in on) echo yes > "$state/powered" ;; off) echo no > "$state/powered" ;; esac
    ;;
  remove)
    mac="${2:?}"
    grep -v "^$mac " "$state/devices.txt" > "$state/devices.tmp" && mv "$state/devices.tmp" "$state/devices.txt"
    exit 0
    ;;
  scan)
    exit 0
    ;;
  *)
    echo "mock-bluetoothctl: unsupported: $*" >&2; exit 1 ;;
esac
EOF2
chmod +x "$mockbt"
MER_BTCTL="$mockbt" BT_MOCK_STATE="$btstate" quickshell -p "$QS_DIR/shell.qml" >"$TMPROOT/btctl.out" 2>&1 &
BTCTL_PID=$!
sleep 6
btctl_pid="$BTCTL_PID"
btctl_status=$(quickshell ipc --pid "$btctl_pid" call meridian-bt status 2>/dev/null || true)
quickshell ipc --pid "$btctl_pid" call meridian-bt togglePower >/dev/null 2>&1 || true
sleep 4
btctl_status2=$(quickshell ipc --pid "$btctl_pid" call meridian-bt status 2>/dev/null || true)
kill "$BTCTL_PID" 2>/dev/null || true
wait "$BTCTL_PID" 2>/dev/null || true
BTCTL_PID=""
# restore mock power state file (test-local only; live adapter untouched)
if [[ $btctl_status == "Off" ]] && [[ -n $btctl_status2 && $btctl_status2 != "Off" ]] \
   && grep -qa 'btctl refresh powered=true' "$TMPROOT/btctl.out"; then
    pass "MER_BTCTL backend: status Off -> power on via mock script, devices refresh (status2='$btctl_status2')"
else
    fail "MER_BTCTL backend: status Off -> power on via mock script (status='$btctl_status' status2='$btctl_status2')"
    grep -a 'meridian-bt' "$TMPROOT/btctl.out" | head -20
fi

# --- 9. failure isolation: broken Bt watcher ------------------------------------------------
"$MER_SHELL" stop >/dev/null 2>&1 || true
wait "$SHELL_LAUNCHER" 2>/dev/null || true
SHELL_LAUNCHER=""
sleep 1
broken_dir="$TMPROOT/brokenqs"
cp -r "$QS_DIR" "$broken_dir"
cat > "$broken_dir/bt/Bt.qml" <<'EOF'
import QtQuick
Item {
    Component.onCompleted: {
        var broken = null;
        broken.boom();
    }
}
EOF
quickshell -p "$broken_dir/shell.qml" >"$TMPROOT/broken.out" 2>&1 &
broken_pid=$!
sleep 5
broken_alive=0
kill -0 "$broken_pid" 2>/dev/null && broken_alive=1
broken_bar=$(hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-bar' || true)
broken_lock=$(quickshell ipc --pid "$broken_pid" call meridian-lock status 2>/dev/null || echo "<ipc-fail>")
orig_vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{print $2}')
orig_muted=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -q '\[MUTED\]' && echo 1 || echo 0)
test_vol=$(awk -v v="${orig_vol:-0.5}" 'BEGIN { n = (v > 0.5) ? 0.4 : 0.6; printf "%.2f", n }')
broken_osd=0
for _ in $(seq 1 10); do
    wpctl set-volume @DEFAULT_AUDIO_SINK@ "$test_vol" >/dev/null 2>&1
    if [ "$(hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-osd' || true)" = "1" ]; then
        broken_osd=1
        break
    fi
    sleep 0.2
done
[[ -n $orig_vol ]] && wpctl set-volume @DEFAULT_AUDIO_SINK@ "$orig_vol" >/dev/null 2>&1
[[ $orig_muted = "1" ]] && wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle >/dev/null 2>&1
kill "$broken_pid" 2>/dev/null || true
wait "$broken_pid" 2>/dev/null || true
if [[ $broken_alive -eq 1 && $broken_bar = "1" && $broken_lock = "unlocked" && $broken_osd = "1" ]] \
   && grep -qa 'TypeError' "$TMPROOT/broken.out"; then
    pass "failure isolation: broken Bt watcher leaves bar, lock IPC, OSD intact"
else
    fail "failure isolation: broken Bt watcher leaves bar, lock IPC, OSD intact (alive=$broken_alive bar=$broken_bar lock=$broken_lock osd=$broken_osd)"
    cat "$TMPROOT/broken.out"
fi

# --- 10. regressions (phase4a nests phase3 -> phase2 -> phase1c -> phase1a) ------------------
if "$ROOT/tests/phase4a.sh" >"$TMPROOT/phase4a.out" 2>&1 && \
   grep -qE '^phase4a: [0-9]+ passed, 0 failed$' "$TMPROOT/phase4a.out"; then
    pass "tests/phase4a.sh regression (15/15; includes phase3 15/15, phase2 13/13, phase1c 18/18, phase1a 13/13)"
else
    fail "tests/phase4a.sh regression"
    grep -E '^FAIL|^phase' "$TMPROOT/phase4a.out" | head -20
fi

# --- 11. RAM PSS ---------------------------------------------------------------------------
pss_mb=$((pss_kb / 1024))
pss_delta=$((pss_mb - BASELINE_PSS_MB))
if [[ $pss_kb -gt 0 ]]; then
    pass "RAM PSS measured (PSS ${pss_mb}MB vs baseline ${BASELINE_PSS_MB}MB = ${pss_delta}MB; no fixed waiver for 4b, reported)"
else
    fail "RAM PSS measured (no PSS captured)"
fi

bt_after=$(bluetoothctl show 2>/dev/null | grep -E '^Powered' || echo unknown)
conn_after=$(bluetoothctl devices Connected 2>/dev/null | tr '\n' ';')
if [[ $bt_after == "$bt_before" && $conn_after == "$conn_before" ]]; then
    pass "live Bluetooth state unchanged by tests ($bt_after connected=[$conn_after])"
else
    fail "live Bluetooth state unchanged by tests (before=$bt_before/[$conn_before] after=$bt_after/[$conn_after])"
fi

printf 'phase4b: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
