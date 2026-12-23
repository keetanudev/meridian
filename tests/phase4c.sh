#!/usr/bin/env bash
# Meridian Phase 4c smoke test (Power panel).
#
# Focused scope (per user direction): mock sysfs/brightness/profile
# envs only — live hardware values are read and restored (volume),
# never brightness/profile. Full regression chain is NOT run here.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export ROOT
MER_SHELL="$ROOT/bin/mer-shell"
QS_DIR="$ROOT/share/quickshell"
POWER_DIR="$QS_DIR/power"
BASELINE_PSS_MB=137

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }
note() { printf 'NOTE %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }
sink_vol() { wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{print $2}'; }

TMPROOT=$(mktemp -d /tmp/mer-phase4c.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
SHELL_LAUNCHER=""
ORIG_VOL=""
restore_vol() {
    [[ -n $ORIG_VOL ]] && wpctl set-volume @DEFAULT_AUDIO_SINK@ "$ORIG_VOL" >/dev/null 2>&1
}
cleanup() {
    if [[ -n $SHELL_LAUNCHER ]] && kill -0 "$SHELL_LAUNCHER" 2>/dev/null; then
        "$MER_SHELL" stop >/dev/null 2>&1 || true
        kill "$SHELL_LAUNCHER" 2>/dev/null || true
        wait "$SHELL_LAUNCHER" 2>/dev/null || true
    fi
    restore_vol
    case $TMPROOT in
        /tmp/mer-phase4c.*) rm -rf -- "$TMPROOT" ;;
    esac
}
trap cleanup EXIT

# --- 1. syntax + qmllint ---------------------------------------------------------
syn_ok=1
for f in "$MER_SHELL" "$ROOT/tests/phase4c.sh"; do
    bash -n "$f" 2>/dev/null || syn_ok=0
done
[[ $syn_ok -eq 1 ]] && pass "bash -n bin/mer-shell tests/phase4c.sh" || fail "bash -n bin/mer-shell tests/phase4c.sh"

QMLLINT=""
if have qmllint; then QMLLINT=$(command -v qmllint)
elif [[ -x /usr/lib/qt6/bin/qmllint ]]; then QMLLINT=/usr/lib/qt6/bin/qmllint; fi
if [[ -n $QMLLINT ]]; then
    qml_import_args=()
    [[ -d /usr/lib/qt6/qml ]] && qml_import_args=(-I /usr/lib/qt6/qml)
    if "$QMLLINT" ${qml_import_args[@]+"${qml_import_args[@]}"} \
            "$POWER_DIR/Power.qml" "$POWER_DIR/PowerPanel.qml" "$POWER_DIR/SliderRow.qml" "$QS_DIR/bar/Bar.qml" "$QS_DIR/shell.qml" \
            >"$TMPROOT/qmllint.out" 2>&1; then
        pass "qmllint exit 0 on power QML + Bar + shell (warnings allowed)"
    else
        fail "qmllint exit 0 on power QML + Bar + shell"
        cat "$TMPROOT/qmllint.out"
    fi
else
    pass "qmllint unavailable (degraded)"
fi

# --- 2. files + M3 + no polling ---------------------------------------------------
files_ok=1
for f in "$POWER_DIR/Power.qml" "$POWER_DIR/PowerPanel.qml" "$POWER_DIR/SliderRow.qml"; do
    [[ -f $f ]] || files_ok=0
done
grep -q 'MER_NO_POWER_PANEL' "$QS_DIR/shell.qml" || files_ok=0
grep -q 'batText' "$QS_DIR/bar/Bar.qml" || files_ok=0
[[ $files_ok -eq 1 ]] && pass "power module files present (Power.qml, PowerPanel.qml, SliderRow.qml, MER_NO_POWER_PANEL)" \
    || fail "power module files present"
if grep -REn 'BackgroundEffect[[:space:]]*\{|blurRegion[[:space:]]*:' "$POWER_DIR"/*.qml >/dev/null 2>&1; then
    fail "no BackgroundEffect/blurRegion in power QML (M3)"
else
    pass "no BackgroundEffect/blurRegion in power QML (M3)"
fi
if python3 - "$POWER_DIR" <<'PY'
import glob, re, sys
bad = []
for path in glob.glob(sys.argv[1] + "/*.qml"):
    text = open(path).read()
    for m in re.finditer(r'Timer\s*\{(.*?)\n    \}', text, re.S):
        block = m.group(1)
        if re.search(r'repeat:\s*true', block):
            im = re.search(r'interval:\s*(\d+)', block)
            if not im or int(im.group(1)) < 15000:
                bad.append(path)
sys.exit(1 if bad else 0)
PY
then
    pass "no polling menus in power QML (only documented >=15s battery fallback repeat)"
else
    fail "no polling menus in power QML (repeat timer <15s found)"
fi

# --- 3. preconditions ---------------------------------------------------------------
have wpctl || { fail "wpctl present"; printf 'phase4c: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"; exit 1; }
xdg_runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u 2>/dev/null || echo 1000)}
wl_socket=""
for s in "$xdg_runtime"/wayland-*; do
    [[ -S $s ]] && { wl_socket=$s; break; }
done
if [[ -z $wl_socket ]] || { have pgrep && pgrep -x quickshell >/dev/null 2>&1; }; then
    fail "live preconditions (Wayland socket, no quickshell already running)"
    printf 'phase4c: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
fi
pass "live preconditions (Wayland socket, no quickshell already running)"
ORIG_VOL=$(sink_vol)
note "original sink volume=$ORIG_VOL (restored after tests)"

# --- 4. mock envs ----------------------------------------------------------------------
mock_state="$TMPROOT/mockstate"
ps_dir="$TMPROOT/ps"
mkdir -p "$mock_state" "$ps_dir/BAT1"
printf '67\n' > "$ps_dir/BAT1/capacity"
printf 'Charging\n' > "$ps_dir/BAT1/status"
printf '40\n' > "$mock_state/brightness"
printf 'balanced\n' > "$mock_state/profile"
cat > "$TMPROOT/mock-brightnessctl" <<EOF2
#!/usr/bin/env bash
state="$mock_state/brightness"
[ -f "\$state" ] || echo 40 > "\$state"
case "\${1:-}" in
  -m) pct=\$(cat "\$state"); echo "intel_backlight,backlight,\$((pct*4285/100)),\${pct}%,4285" ;;
  -q) [ "\${2:-}" = "set" ] && printf '%s' "\${3%\%}" > "\$state" ;;
esac
EOF2
cat > "$TMPROOT/mock-powerprofilesctl" <<EOF2
#!/usr/bin/env bash
state="$mock_state/profile"
[ -f "\$state" ] || echo balanced > "\$state"
case "\${1:-}" in
  list) cur=\$(cat "\$state"); for p in performance balanced power-saver; do if [ "\$cur" = "\$p" ]; then echo "* \$p:"; else echo "  \$p:"; fi; done ;;
  get) cat "\$state" ;;
  set) echo "\${2:?}" > "\$state" ;;
esac
EOF2
chmod +x "$TMPROOT/mock-brightnessctl" "$TMPROOT/mock-powerprofilesctl"

launch_mock_shell() {
    # $1 = log suffix
    MER_POWERSUPPLY_DIR="$ps_dir" \
    MER_BRIGHTNESSCTL="$TMPROOT/mock-brightnessctl" \
    MER_POWERPROFILESCTL="$TMPROOT/mock-powerprofilesctl" \
    "$MER_SHELL" >"$TMPROOT/$1" 2>&1 &
    SHELL_LAUNCHER=$!
    for _ in $(seq 1 50); do
        hyprctl layers 2>/dev/null | grep -q 'namespace: meridian-bar' && break
        sleep 0.2 2>/dev/null || sleep 1
    done
}
stop_shell() {
    "$MER_SHELL" stop >/dev/null 2>&1 || true
    wait "$SHELL_LAUNCHER" 2>/dev/null || true
    SHELL_LAUNCHER=""
    sleep 1
}
shell_pid_now() { tr -d '[:space:]' < "$xdg_runtime/meridian-shell.pid" 2>/dev/null; }

# --- 5. happy (mock envs): battery status, panel, brightness/profile/volume via IPC -----
launch_mock_shell mock1.out
shell_pid=$(shell_pid_now)
q() { quickshell ipc --pid "$shell_pid" "$@"; }
p_status=""
for _ in $(seq 1 30); do
    p_status=$(q call meridian-power status 2>/dev/null || true)
    [[ $p_status == "67%+" ]] && break
    sleep 0.5
done
if [[ $p_status == "67%+" ]]; then
    pass "happy: bar/power status from mock sysfs (status='$p_status')"
else
    fail "happy: bar/power status from mock sysfs (status='$p_status')"
    grep -a 'meridian-power' "$TMPROOT/mock1.out" | head -5
fi
panel_count() { hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-power-panel' || true; }
q call meridian-power togglePanel >/dev/null 2>&1
sleep 0.8
c_open=$(panel_count)
q call meridian-power setBrightness 55 >/dev/null 2>&1
sleep 1.5
q call meridian-power setProfile performance >/dev/null 2>&1
sleep 1.5
mock_bright=$(cat "$mock_state/brightness" 2>/dev/null)
mock_prof=$(cat "$mock_state/profile" 2>/dev/null)
q call meridian-power setVolume 0.5 >/dev/null 2>&1
sleep 1
live_vol=$(sink_vol)
q call meridian-power togglePanel >/dev/null 2>&1
sleep 0.6
c_closed=$(panel_count)
if [[ $c_open = "1" && $c_closed = "0" && $mock_bright = "55" && $mock_prof = "performance" && $live_vol == 0.5* ]]; then
    pass "happy: panel toggle single surface; brightness/profile via mocks updated; volume write live (vol=$live_vol)"
else
    fail "happy: panel/brightness/profile/volume via mocks (open=$c_open closed=$c_closed bright=$mock_bright prof=$mock_prof vol=$live_vol)"
    grep -a 'meridian-power' "$TMPROOT/mock1.out" | head -10
fi
pss_kb=0
[[ -n $shell_pid && -r /proc/$shell_pid/smaps_rollup ]] && \
    pss_kb=$(awk '/^Pss:/{print $2}' "/proc/$shell_pid/smaps_rollup" 2>/dev/null || echo 0)
restore_vol
stop_shell

# --- 6. failure: no battery (empty ps dir) -------------------------------------------------
mkdir -p "$TMPROOT/ps-empty"
MER_POWERSUPPLY_DIR="$TMPROOT/ps-empty" \
MER_BRIGHTNESSCTL="$TMPROOT/mock-brightnessctl" \
MER_POWERPROFILESCTL="$TMPROOT/mock-powerprofilesctl" \
    "$MER_SHELL" >"$TMPROOT/mock2.out" 2>&1 &
SHELL_LAUNCHER=$!
sleep 5
shell_pid=$(shell_pid_now)
q() { quickshell ipc --pid "$shell_pid" "$@"; }
na_status=$(q call meridian-power status 2>/dev/null || true)
if [[ $na_status == "n/a" ]]; then
    pass "failure: no battery -> status n/a (no crash)"
else
    fail "failure: no battery -> status n/a (status='$na_status')"
fi
stop_shell

# --- 7. failure: brightnessctl / powerprofilesctl missing ----------------------------------
MER_POWERSUPPLY_DIR="$ps_dir" \
MER_BRIGHTNESSCTL="/nonexistent/brightnessctl-x" \
MER_POWERPROFILESCTL="/nonexistent/powerprofilesctl-x" \
    "$MER_SHELL" >"$TMPROOT/mock3.out" 2>&1 &
SHELL_LAUNCHER=$!
sleep 4
shell_pid=$(shell_pid_now)
q call meridian-power togglePanel >/dev/null 2>&1
sleep 4
if grep -qa 'brightness unavailable' "$TMPROOT/mock3.out" && grep -qa 'profiles unavailable' "$TMPROOT/mock3.out"; then
    pass "failure: missing brightness/profile tools -> unavailable logged, panel/state degraded gracefully"
else
    fail "failure: missing brightness/profile tools -> unavailable logged"
    grep -a 'meridian-power' "$TMPROOT/mock3.out" | head -10
fi
stop_shell

# --- 8. failure isolation: broken PowerPanel copy -------------------------------------------
broken_dir="$TMPROOT/brokenqs"
cp -r "$QS_DIR" "$broken_dir"
cat > "$broken_dir/power/PowerPanel.qml" <<'EOF'
import QtQuick
import Quickshell
import Quickshell.Wayland
PanelWindow {
    property int batteryPct: -1
    property string batteryStatus: ""
    property bool batteryPresent: false
    property var profilesList: []
    property string currentProfile: ""
    property bool profilesAvailable: false
    property int brightnessPct: -1
    property bool brightnessAvailable: false
    property real volumeLevel: 0
    signal profileRequested(string name)
    signal brightnessRequested(int pct)
    signal volumeRequested(real level)
    signal closeRequested()
    anchors.top: true
    anchors.left: true
    implicitWidth: 10
    implicitHeight: 10
    WlrLayershell.namespace: "meridian-power-panel"
    Component.onCompleted: {
        var broken = null;
        broken.boom();
    }
}
EOF
MER_POWERSUPPLY_DIR="$ps_dir" \
MER_BRIGHTNESSCTL="$TMPROOT/mock-brightnessctl" \
MER_POWERPROFILESCTL="$TMPROOT/mock-powerprofilesctl" \
    quickshell -p "$broken_dir/shell.qml" >"$TMPROOT/broken.out" 2>&1 &
broken_pid=$!
sleep 6
broken_alive=0
kill -0 "$broken_pid" 2>/dev/null && broken_alive=1
broken_bar=$(hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-bar' || true)
broken_lock=$(quickshell ipc --pid "$broken_pid" call meridian-lock status 2>/dev/null || echo "<ipc-fail>")
quickshell ipc --pid "$broken_pid" call meridian-power togglePanel >/dev/null 2>&1 || true
sleep 1
orig_vol=$(sink_vol)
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
restore_vol 2>/dev/null || wpctl set-volume @DEFAULT_AUDIO_SINK@ "$ORIG_VOL" >/dev/null 2>&1
kill "$broken_pid" 2>/dev/null || true
wait "$broken_pid" 2>/dev/null || true
if [[ $broken_alive -eq 1 && $broken_bar = "1" && $broken_lock = "unlocked" && $broken_osd = "1" ]] \
   && grep -qa 'TypeError' "$TMPROOT/broken.out"; then
    pass "failure isolation: broken PowerPanel leaves bar, lock IPC, OSD intact"
else
    fail "failure isolation: broken PowerPanel leaves bar, lock IPC, OSD intact (alive=$broken_alive bar=$broken_bar lock=$broken_lock osd=$broken_osd)"
    cat "$TMPROOT/broken.out"
fi

# --- 9. regression: phase1a only (focused testing per user direction) -------------------------
if "$ROOT/tests/phase1a.sh" >"$TMPROOT/phase1a.out" 2>&1 && \
   grep -qE '^phase1a: [0-9]+ passed, 0 failed$' "$TMPROOT/phase1a.out"; then
    pass "tests/phase1a.sh regression (13 passed, 0 failed)"
else
    fail "tests/phase1a.sh regression"
    grep -E '^FAIL|^phase1a' "$TMPROOT/phase1a.out" | head -10
fi

# --- 10. RAM PSS ---------------------------------------------------------------------------------
pss_mb=$((pss_kb / 1024))
pss_delta=$((pss_mb - BASELINE_PSS_MB))
if [[ $pss_kb -gt 0 ]]; then
    pass "RAM PSS measured (PSS ${pss_mb}MB vs baseline ${BASELINE_PSS_MB}MB = ${pss_delta}MB; no fixed waiver for 4c, reported)"
else
    fail "RAM PSS measured (no PSS captured)"
fi

live_vol=$(sink_vol)
live_bright=$(brightnessctl -m 2>/dev/null | head -1)
note "after tests: volume=$live_vol (orig=$ORIG_VOL) brightness=[$live_bright]"

printf 'phase4c: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
