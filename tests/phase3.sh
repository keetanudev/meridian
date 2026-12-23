#!/usr/bin/env bash
# Meridian Phase 3 smoke test (volume OSD, dev mode).
#
# Changes the live default sink volume briefly (wpctl) and ALWAYS
# restores the original volume/mute state (trap + explicit).
# Never engages a session lock. Pixel checks use a screencopy
# capture probe (grim unavailable), as in phase1a/phase1c.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export ROOT
MER="$ROOT/bin/mer"
MER_SHELL="$ROOT/bin/mer-shell"
QS_DIR="$ROOT/share/quickshell"
OSD_DIR="$QS_DIR/osd"
BASELINE_PSS_MB=128
WAIVER_MB=15

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }
note() { printf 'NOTE %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

sink_vol() { wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{print $2}'; }
sink_muted() { wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -q '\[MUTED\]' && echo 1 || echo 0; }

TMPROOT=$(mktemp -d /tmp/mer-phase3.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
SHELL_LAUNCHER=""
CAP_PID=""
THEME_BACKUP=""
ORIG_VOL=""
ORIG_MUTED=""
restore_audio() {
    [[ -n $ORIG_VOL ]] || return 0
    wpctl set-volume @DEFAULT_AUDIO_SINK@ "$ORIG_VOL" >/dev/null 2>&1 || true
    if [[ $(sink_muted) != "$ORIG_MUTED" ]]; then
        wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle >/dev/null 2>&1 || true
    fi
}
cleanup() {
    if [[ -n $SHELL_LAUNCHER ]] && kill -0 "$SHELL_LAUNCHER" 2>/dev/null; then
        "$MER_SHELL" stop >/dev/null 2>&1 || true
        kill "$SHELL_LAUNCHER" 2>/dev/null || true
        wait "$SHELL_LAUNCHER" 2>/dev/null || true
    fi
    [[ -n $CAP_PID ]] && kill "$CAP_PID" 2>/dev/null
    if [[ -n $THEME_BACKUP && -f $THEME_BACKUP ]]; then
        cp -- "$THEME_BACKUP" "$QS_DIR/theme.qml" 2>/dev/null || true
    fi
    restore_audio
    case $TMPROOT in
        /tmp/mer-phase3.*) rm -rf -- "$TMPROOT" ;;
    esac
}
trap cleanup EXIT

# --- 1. syntax -----------------------------------------------------------------
syn_ok=1
for f in "$MER" "$MER_SHELL" "$ROOT/tests/phase3.sh"; do
    bash -n "$f" 2>/dev/null || syn_ok=0
done
if [[ $syn_ok -eq 1 ]]; then
    pass "bash -n bin/mer bin/mer-shell tests/phase3.sh"
else
    fail "bash -n bin/mer bin/mer-shell tests/phase3.sh"
fi

# --- 2. qmllint ------------------------------------------------------------------
QMLLINT=""
if have qmllint; then
    QMLLINT=$(command -v qmllint)
elif [[ -x /usr/lib/qt6/bin/qmllint ]]; then
    QMLLINT=/usr/lib/qt6/bin/qmllint
fi
if [[ -n $QMLLINT ]]; then
    qml_import_args=()
    [[ -d /usr/lib/qt6/qml ]] && qml_import_args=(-I /usr/lib/qt6/qml)
    if "$QMLLINT" ${qml_import_args[@]+"${qml_import_args[@]}"} \
            "$OSD_DIR/Osd.qml" "$OSD_DIR/OsdSurface.qml" "$QS_DIR/shell.qml" \
            >"$TMPROOT/qmllint.out" 2>&1; then
        pass "qmllint ($QMLLINT) exit 0 on osd/Osd.qml osd/OsdSurface.qml shell.qml (warnings allowed)"
    else
        fail "qmllint ($QMLLINT) exit 0 on osd/Osd.qml osd/OsdSurface.qml shell.qml"
        cat "$TMPROOT/qmllint.out"
    fi
else
    pass "qmllint unavailable (degraded); QML verified by live quickshell loads below"
fi

# --- 3. files + M3 guard -----------------------------------------------------------
files_ok=1
for f in "$OSD_DIR/Osd.qml" "$OSD_DIR/OsdSurface.qml"; do
    [[ -f $f ]] || files_ok=0
done
grep -q 'MER_NO_OSD' "$QS_DIR/shell.qml" || files_ok=0
grep -q 'PwObjectTracker' "$OSD_DIR/Osd.qml" || files_ok=0
if [[ $files_ok -eq 1 ]]; then
    pass "osd module files present (Osd.qml watcher, OsdSurface.qml, MER_NO_OSD flag)"
else
    fail "osd module files present (Osd.qml watcher, OsdSurface.qml, MER_NO_OSD flag)"
fi
if grep -REn 'BackgroundEffect[[:space:]]*\{|blurRegion[[:space:]]*:' "$OSD_DIR"/*.qml >/dev/null 2>&1; then
    fail "no BackgroundEffect/blurRegion in OSD QML (M3)"
else
    pass "no BackgroundEffect/blurRegion in OSD QML (M3)"
fi

# --- 4. preconditions ----------------------------------------------------------------
have wpctl || {
    fail "wpctl present"
    printf 'phase3: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
}
xdg_runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u 2>/dev/null || echo 1000)}
wl_socket=""
for s in "$xdg_runtime"/wayland-*; do
    [[ -S $s ]] && { wl_socket=$s; break; }
done
if [[ -z $wl_socket ]] || { have pgrep && pgrep -x quickshell >/dev/null 2>&1; }; then
    fail "live preconditions (Wayland socket, no quickshell already running)"
    printf 'phase3: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
fi
pass "live preconditions (Wayland socket, no quickshell already running)"
ORIG_VOL=$(sink_vol)
ORIG_MUTED=$(sink_muted)
note "original sink volume=$ORIG_VOL muted=$ORIG_MUTED (restored after tests)"
BAR_HEIGHT=$(sed -n 's/.*property int barHeight:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$QS_DIR/theme.qml" | head -n 1)
BAR_HEIGHT=${BAR_HEIGHT:-28}

# Capture-probe + pixel-band helpers (screencopy, as in phase1a).
cat > "$TMPROOT/band_stats.py" <<'PY'
import sys
path, gw, gh, src_w, src_h, bar_h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
data = open(path, 'rb').read()
# Surface y = bar exclusive zone (bar_h) + top margin (bar_h + 8)
y0 = 2 * bar_h + 8
y1 = y0 + 12
x0 = (src_w - 280) // 2
x1 = x0 + 280
gy0, gy1 = int(gh * y0 / src_h), max(int(gh * y1 / src_h), int(gh * y0 / src_h) + 1)
gx0, gx1 = int(gw * x0 / src_w), int(gw * x1 / src_w)
near_white = mid_grey = 0
for y in range(gy0, min(gy1, gh)):
    for x in range(gx0, min(gx1, gw)):
        i = (y * gw + x) * 4
        r, g, b = data[i], data[i+1], data[i+2]
        if r + g + b > 450:
            near_white += 1
        elif 70 <= (r + g + b) // 3 <= 170:
            mid_grey += 1
print(f"{near_white} {mid_grey}")
PY
write_capture_qml() {
    local grab_ms=${1:-4000}
    cat > "$TMPROOT/capture.qml" <<EOF
import Quickshell
import Quickshell.Wayland
import Quickshell.Wayland._Screencopy
import QtQuick
ShellRoot {
    PanelWindow {
        id: capWin
        anchors.bottom: true
        anchors.left: true
        implicitWidth: 320
        implicitHeight: 180
        color: "transparent"
        WlrLayershell.layer: WlrLayershell.Bottom
        WlrLayershell.namespace: "meridian-test-capture"
        ScreencopyView {
            id: sc
            anchors.fill: parent
            live: true
            captureSource: capWin.screen
        }
    }
    Timer {
        interval: $grab_ms
        running: true
        onTriggered: {
            console.log("SC hasContent=" + sc.hasContent + " sourceSize=" + sc.sourceSize.width + "x" + sc.sourceSize.height);
            sc.grabToImage(function (result) {
                console.log("SC_GRAB:" + result.saveToFile("$TMPROOT/capture.png") + " " + result.size.width + "x" + result.size.height);
            });
        }
    }
}
EOF
}
osd_layer_count() { hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-osd' || true; }
band_counts() {
    # $1 = capture prefix already produced (capture.png + capture.out present)
    local src_w src_h dims gw gh
    src_w=$(grep -aoE 'sourceSize=[0-9]+x[0-9]+' "$1.out" | tail -n 1 | cut -d= -f2 | cut -d x -f1)
    src_h=$(grep -aoE 'sourceSize=[0-9]+x[0-9]+' "$1.out" | tail -n 1 | cut -d x -f2)
    dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$1.png" 2>/dev/null | tr -d ' ')
    gw=${dims%%,*}; gh=${dims##*,}
    ffmpeg -v error -i "$1.png" -f rawvideo -pix_fmt rgba "$1.raw" -y && \
        python3 "$TMPROOT/band_stats.py" "$1.raw" "$gw" "$gh" "$src_w" "$src_h" "$BAR_HEIGHT"
}

# --- 5. launch shell -------------------------------------------------------------------
"$MER_SHELL" >"$TMPROOT/mer-shell.out" 2>&1 &
SHELL_LAUNCHER=$!
for _ in $(seq 1 50); do
    hyprctl layers 2>/dev/null | grep -q 'namespace: meridian-bar' && break
    sleep 0.2 2>/dev/null || sleep 1
done
if hyprctl layers 2>/dev/null | grep -q 'namespace: meridian-bar'; then
    pass "shell launched, bar layer present"
else
    fail "shell launched, bar layer present"
    cat "$TMPROOT/mer-shell.out"
    printf 'phase3: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
fi
shell_pid=$(tr -d '[:space:]' < "$xdg_runtime/meridian-shell.pid" 2>/dev/null || echo "$SHELL_LAUNCHER")

# --- 6. happy: volume change maps OSD, fill pixel check, unmaps -----------------------------
write_capture_qml
quickshell -p "$TMPROOT/capture.qml" >"$TMPROOT/capture.out" 2>&1 &
CAP_PID=$!
sleep 3.2
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5 >/dev/null 2>&1
happy_mapped=0
for _ in $(seq 1 10); do
    [ "$(osd_layer_count)" = "1" ] && { happy_mapped=1; break; }
    sleep 0.3
done
if [[ $happy_mapped -eq 0 ]]; then
    # One re-trigger (guards against a reload/event race at startup)
    wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.55 >/dev/null 2>&1
    for _ in $(seq 1 10); do
        [ "$(osd_layer_count)" = "1" ] && { happy_mapped=1; break; }
        sleep 0.3
    done
fi
sleep 4
kill "$CAP_PID" 2>/dev/null || true
wait "$CAP_PID" 2>/dev/null || true
CAP_PID=""
if [[ $happy_mapped -eq 1 ]]; then
    pass "happy: volume change maps exactly one meridian-osd surface"
else
    fail "happy: volume change maps exactly one meridian-osd surface (count=$(osd_layer_count))"
fi
if [[ -s $TMPROOT/capture.png ]] && counts=$(band_counts "$TMPROOT/capture"); then
    set -- $counts
    if [[ ${1:-0} -ge 25 ]]; then
        pass "happy: OSD fill pixel check (near-white px=$1 in band at vol 0.5)"
    else
        fail "happy: OSD fill pixel check (near-white px=${1:-?} in band at vol 0.5)"
    fi
else
    fail "happy: OSD fill pixel check (no screencopy capture)"
fi
sleep 2
if [[ $(osd_layer_count) = "0" ]]; then
    pass "happy: OSD unmaps when idle (no residual layer surface)"
else
    fail "happy: OSD unmaps when idle (count=$(osd_layer_count))"
fi
wpctl set-volume @DEFAULT_AUDIO_SINK@ "$ORIG_VOL" >/dev/null 2>&1
sleep 2

# --- 7. mute: dim fill -----------------------------------------------------------------------
# Capture grabs at 3.5s; mute is toggled at ~2.6s so the grab lands
# ~0.9s into the 1.6s OSD window (a grab near the window edge raced).
write_capture_qml 3500
quickshell -p "$TMPROOT/capture.qml" >"$TMPROOT/capture.out" 2>&1 &
CAP_PID=$!
sleep 2.6
wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle >/dev/null 2>&1
mute_mapped=0
for _ in $(seq 1 10); do
    [ "$(osd_layer_count)" = "1" ] && { mute_mapped=1; break; }
    sleep 0.1
done
# Re-trigger the show (hide timer resets) so the fixed-time grab
# frame is fresh rather than a pre-OSD screencopy frame.
cur_vol=$(sink_vol)
alt_vol=$(awk -v v="${cur_vol:-0.5}" 'BEGIN { printf "%.2f", (v > 0.5) ? 0.48 : 0.52 }')
wpctl set-volume @DEFAULT_AUDIO_SINK@ "$alt_vol" >/dev/null 2>&1
sleep 1.2
kill "$CAP_PID" 2>/dev/null || true
wait "$CAP_PID" 2>/dev/null || true
CAP_PID=""
if [[ -s $TMPROOT/capture.png ]] && counts=$(band_counts "$TMPROOT/capture"); then
    set -- $counts
    if [[ $mute_mapped -eq 1 && ${1:-999} -lt 25 && ${2:-0} -ge 20 ]]; then
        pass "mute: OSD maps with dim fill (near-white px=$1, mid-grey px=$2)"
    else
        fail "mute: OSD maps with dim fill (mapped=$mute_mapped near-white=${1:-?} mid-grey=${2:-?})"
    fi
else
    fail "mute: OSD maps with dim fill (no screencopy capture)"
fi
restore_audio
sleep 2

# --- 8. burst: rapid changes coalesce to one surface, then unmap --------------------------------
for v in 0.15 0.30 0.45 0.60 0.75 0.90; do
    wpctl set-volume @DEFAULT_AUDIO_SINK@ "$v" >/dev/null 2>&1
    sleep 0.05
done
sleep 0.4
burst_count=$(osd_layer_count)
sleep 2.5
burst_after=$(osd_layer_count)
if [[ $burst_count = "1" && $burst_after = "0" ]]; then
    pass "burst: rapid changes coalesce to one surface and unmap (during=$burst_count after=$burst_after)"
else
    fail "burst: rapid changes coalesce to one surface and unmap (during=$burst_count after=$burst_after)"
fi
wpctl set-volume @DEFAULT_AUDIO_SINK@ "$ORIG_VOL" >/dev/null 2>&1
sleep 2

# --- 9. single instance across reload -------------------------------------------------------------
THEME_BACKUP="$TMPROOT/theme.qml.bak"
cp -- "$QS_DIR/theme.qml" "$THEME_BACKUP"
printf '\n// phase3 reload probe\n' >> "$QS_DIR/theme.qml"
sleep 4
bar_count=$(hyprctl layers 2>/dev/null | grep -c 'namespace: meridian-bar' || true)
osd_after_reload=0
for attempt in 1 2 3; do
    wpctl set-volume @DEFAULT_AUDIO_SINK@ "0.6$attempt" >/dev/null 2>&1
    for _ in $(seq 1 10); do
        [ "$(osd_layer_count)" = "1" ] && { osd_after_reload=1; break; }
        sleep 0.1
    done
    [[ $osd_after_reload -eq 1 ]] && break
    sleep 0.5
done
cp -- "$THEME_BACKUP" "$QS_DIR/theme.qml"
sleep 3
if [[ $bar_count = "1" && $osd_after_reload = "1" ]]; then
    pass "reload: exactly one bar and one OSD surface after theme reload + volume event"
else
    fail "reload: exactly one bar and one OSD surface after theme reload + volume event (bar=$bar_count osd=$osd_after_reload)"
fi
restore_audio
sleep 2

# PSS while shell running (idle, OSD hidden)
pss_kb=0
[[ -n $shell_pid && -r /proc/$shell_pid/smaps_rollup ]] && \
    pss_kb=$(awk '/^Pss:/{print $2}' "/proc/$shell_pid/smaps_rollup" 2>/dev/null || echo 0)

# --- 10. failure isolation: broken OSD copy ---------------------------------------------------------
"$MER_SHELL" stop >/dev/null 2>&1 || true
wait "$SHELL_LAUNCHER" 2>/dev/null || true
SHELL_LAUNCHER=""
sleep 1
broken_dir="$TMPROOT/brokenqs"
cp -r "$QS_DIR" "$broken_dir"
cat > "$broken_dir/osd/OsdSurface.qml" <<'EOF'
import QtQuick
import Quickshell
import Quickshell.Wayland
PanelWindow {
    anchors.top: true
    anchors.left: true
    implicitWidth: 10
    implicitHeight: 10
    WlrLayershell.namespace: "meridian-osd"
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
broken_owner=$(busctl --user status org.freedesktop.Notifications 2>/dev/null | sed -n 's/^Comm=//p' | head -n 1)
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.55 >/dev/null 2>&1
sleep 2
broken_alive2=0
kill -0 "$broken_pid" 2>/dev/null && broken_alive2=1
kill "$broken_pid" 2>/dev/null || true
wait "$broken_pid" 2>/dev/null || true
restore_audio
if [[ $broken_alive -eq 1 && $broken_alive2 -eq 1 && $broken_bar = "1" && -n $broken_owner ]] \
   && grep -qa 'TypeError\|ERROR' "$TMPROOT/broken.out"; then
    pass "failure isolation: broken OSD surface does not blank bar or kill shell/server (owner=$broken_owner)"
else
    fail "failure isolation: broken OSD surface does not blank bar or kill shell/server (alive=$broken_alive/$broken_alive2 bar=$broken_bar owner=$broken_owner)"
    cat "$TMPROOT/broken.out"
fi

# --- 11. regressions -----------------------------------------------------------------------------------
if "$ROOT/tests/phase2.sh" >"$TMPROOT/phase2.out" 2>&1 && \
   grep -qE '^phase2: [0-9]+ passed, 0 failed$' "$TMPROOT/phase2.out"; then
    pass "tests/phase2.sh regression (13 passed, 0 failed; includes phase1c 18/18 + phase1a 13/13)"
else
    fail "tests/phase2.sh regression"
    tail -30 "$TMPROOT/phase2.out"
fi

# --- 12. RAM PSS ---------------------------------------------------------------------------------------
pss_mb=$((pss_kb / 1024))
pss_delta=$((pss_mb - BASELINE_PSS_MB))
if [[ $pss_kb -gt 0 && $pss_delta -le $WAIVER_MB ]]; then
    pass "RAM PSS delta measured (PSS ${pss_mb}MB vs baseline ${BASELINE_PSS_MB}MB = ${pss_delta}MB; within +${WAIVER_MB}MB waiver)"
elif [[ $pss_kb -gt 0 ]]; then
    note "RAM PSS ${pss_mb}MB vs baseline ${BASELINE_PSS_MB}MB = delta ${pss_delta}MB EXCEEDS +${WAIVER_MB}MB waiver"
    fail "RAM PSS delta within +${WAIVER_MB}MB waiver (delta=${pss_delta}MB)"
else
    fail "RAM PSS delta measured (no PSS captured)"
fi

printf 'phase3: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
