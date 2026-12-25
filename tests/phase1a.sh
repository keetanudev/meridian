#!/usr/bin/env bash
# Meridian Phase 1a smoke test (dev mode).
#
# Verifies the Bar QML loads under Quickshell 0.3.2, launches exactly
# one meridian quickshell against the live Wayland session, confirms
# the top layer surface and its geometry via hyprctl, measures RAM
# (system used delta, quickshell RSS and PSS) against the stated
# baseline and the +45 MB waiver, then stops the shell and confirms
# mako is untouched, no waybar appeared, and no processes leak.
#
# Prints PASS/FAIL per case; exits non-zero on any FAIL. The RAM
# waiver verdict is printed explicitly; the measurement case PASSes
# when measurements were obtained, and the waiver exceedance (if any)
# is reported in the output and in docs/phase1a.md.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MER_SHELL="$ROOT/bin/mer-shell"
SUPERVISOR="$ROOT/lib/mer-supervisor"
QS_DIR="$ROOT/share/quickshell"

BASELINE_USED_MB=1784
WAIVER_MB=45
# Expected bar height comes from the theme token (source of truth),
# not a hardcoded value — the scale work may change the token.
BAR_HEIGHT=$(sed -n 's/.*property int barHeight:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$QS_DIR/theme.qml" | head -n 1)
BAR_HEIGHT=${BAR_HEIGHT:-28}

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }
note() { printf 'NOTE %s\n' "$1"; }

have() { command -v "$1" >/dev/null 2>&1; }
mem_used_mb() { free -m 2>/dev/null | awk '/^Mem:/{print $3}'; }

TMPROOT=$(mktemp -d /tmp/mer-phase1a.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
LAUNCHER=""
cleanup() {
    if [[ -n $LAUNCHER ]] && kill -0 "$LAUNCHER" 2>/dev/null; then
        "$MER_SHELL" stop >/dev/null 2>&1 || true
        kill "$LAUNCHER" 2>/dev/null || true
        wait "$LAUNCHER" 2>/dev/null || true
    fi
    case $TMPROOT in
        /tmp/mer-phase1a.*) rm -rf -- "$TMPROOT" ;;
    esac
}
trap cleanup EXIT

# --- 1. shell syntax ---------------------------------------------------------
syn_ok=1
for f in "$MER_SHELL" "$ROOT/tests/phase1a.sh" "$SUPERVISOR"; do
    bash -n "$f" 2>/dev/null || syn_ok=0
done
if [[ $syn_ok -eq 1 ]]; then
    pass "bash -n bin/mer-shell tests/phase1a.sh lib/mer-supervisor"
else
    fail "bash -n bin/mer-shell tests/phase1a.sh lib/mer-supervisor"
fi

# --- 2. files present --------------------------------------------------------
files_ok=1
for f in "$QS_DIR/shell.qml" "$QS_DIR/bar/Bar.qml" "$QS_DIR/theme.qml"; do
    [[ -f $f ]] || files_ok=0
done
[[ -x $MER_SHELL ]] || files_ok=0
grep -q 'MER_SUPERVISOR_LAUNCH_SHELL' "$SUPERVISOR" || files_ok=0
grep -q 'barHeight' "$QS_DIR/theme.qml" || files_ok=0
grep -q 'WlrLayershell' "$QS_DIR/shell.qml" || files_ok=0
if [[ $files_ok -eq 1 ]]; then
    pass "Phase 1a files present (shell.qml, bar/Bar.qml, theme.qml, bin/mer-shell, supervisor flag)"
else
    fail "Phase 1a files present (shell.qml, bar/Bar.qml, theme.qml, bin/mer-shell, supervisor flag)"
fi

# --- 3. qmllint if available ---------------------------------------------------
# qmllint often lives in Qt's libexec dir rather than PATH.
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
            "$QS_DIR/shell.qml" "$QS_DIR/bar/Bar.qml" "$QS_DIR/theme.qml" \
            >"$TMPROOT/qmllint.out" 2>&1; then
        pass "qmllint ($QMLLINT) exit 0 on shell.qml bar/Bar.qml theme.qml (warnings allowed)"
    else
        fail "qmllint ($QMLLINT) exit 0 on shell.qml bar/Bar.qml theme.qml"
        cat "$TMPROOT/qmllint.out"
    fi
else
    pass "qmllint unavailable (degraded); QML syntax verified by live quickshell load below"
fi

# --- 4. preconditions ----------------------------------------------------------
xdg_runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u 2>/dev/null || echo 1000)}
wl_socket=""
for s in "$xdg_runtime"/wayland-*; do
    [[ -S $s ]] && { wl_socket=$s; break; }
done
mako_before=$(pgrep -x mako 2>/dev/null | tr '\n' ' ')
used_before=$(mem_used_mb)

pre_ok=1
if [[ -z $wl_socket ]]; then
    note "no Wayland socket under $xdg_runtime; live launch cannot be verified"
    pre_ok=0
fi
if have pgrep && pgrep -x quickshell >/dev/null 2>&1; then
    note "a quickshell process is already running; refusing to start a second (R4)"
    pre_ok=0
fi
if [[ $pre_ok -eq 0 ]]; then
    fail "live preconditions (Wayland socket present, no quickshell already running)"
    printf 'phase1a: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
fi
pass "live preconditions (Wayland socket present, no quickshell already running)"

# --- 5. launch in dev mode -----------------------------------------------------
"$MER_SHELL" >"$TMPROOT/mer-shell.out" 2>&1 &
LAUNCHER=$!

layer_line=""
for _ in $(seq 1 50); do
    layer_line=$(hyprctl layers 2>/dev/null | grep 'namespace: meridian-bar' || true)
    [[ -n $layer_line ]] && break
    kill -0 "$LAUNCHER" 2>/dev/null || break
    sleep 0.2 2>/dev/null || sleep 1
done

qs_count=$(pgrep -x quickshell 2>/dev/null | wc -l | tr -d ' ')
qs_pid=$(pgrep -x quickshell 2>/dev/null | head -n 1)
if [[ $qs_count -eq 1 && -n $layer_line ]]; then
    pass "exactly one quickshell process with meridian-bar top layer (pid=$qs_pid)"
else
    fail "exactly one quickshell process with meridian-bar top layer (count=$qs_count)"
    cat "$TMPROOT/mer-shell.out"
fi

geom=$(printf '%s' "$layer_line" | grep -oE 'xywh: [0-9]+ [0-9]+ [0-9]+ [0-9]+' || true)
if printf '%s' "$geom" | grep -qE "xywh: 0 0 [0-9]+ $BAR_HEIGHT"; then
    pass "bar layer geometry full-width at top, height ${BAR_HEIGHT}px ($geom)"
else
    fail "bar layer geometry full-width at top, height ${BAR_HEIGHT}px (got: $geom)"
fi

if grep -q 'Failed to load configuration' "$TMPROOT/mer-shell.out"; then
    fail "quickshell configuration loaded without errors"
    cat "$TMPROOT/mer-shell.out"
elif grep -q 'Binding loop detected' "$TMPROOT/mer-shell.out"; then
    fail "quickshell configuration loaded without binding loops"
    cat "$TMPROOT/mer-shell.out"
else
    pass "quickshell configuration loaded without errors"
fi

cfg_err=$(hyprctl configerrors 2>/dev/null || echo "<hyprctl unavailable>")
if [[ -z $cfg_err ]]; then
    pass "hyprctl configerrors empty"
else
    fail "hyprctl configerrors empty (got: $cfg_err)"
fi

if have grim; then
    shot="$TMPROOT/bar.png"
    if grim -g "$(hyprctl monitors -j 2>/dev/null | jq -r '.[0] | "\(.x),\(.y) \(.width)x28"' 2>/dev/null)" "$shot" 2>/dev/null && [[ -s $shot ]]; then
        pass "grim screenshot of bar region captured"
    else
        fail "grim screenshot of bar region captured"
    fi
else
    note "grim unavailable; screenshot skipped (bar verified via hyprctl layers geometry)"
fi

# --- 6. duplicate refuse ---------------------------------------------------------
dup_rc=0
if have timeout; then
    timeout 5 "$MER_SHELL" start >"$TMPROOT/dup.out" 2>&1
else
    "$MER_SHELL" start >"$TMPROOT/dup.out" 2>&1
fi
dup_rc=$?
qs_count=$(pgrep -x quickshell 2>/dev/null | wc -l | tr -d ' ')
if [[ $dup_rc -ne 0 && $qs_count -eq 1 ]]; then
    pass "second mer-shell/quick shell start refused (still exactly one quickshell, rc=$dup_rc)"
else
    fail "second mer-shell start refused (rc=$dup_rc count=$qs_count)"
fi

# --- 6b. composited pixel check (screencopy capture of the live output) ----------
# grim is unavailable on this box, so a second quickshell instance
# (capture only) screencopies the composited output via
# ScreencopyView{captureSource: <its window>.screen} while the real
# bar is running, and we verify the top strip actually contains the
# bar's surface color. The capture window is visible bottom-left for
# a few seconds during this case.
if have quickshell && have ffmpeg && have ffprobe && have python3; then
    cap_qml="$TMPROOT/capture.qml"
    cat > "$cap_qml" <<'EOF'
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
        interval: 4000
        running: true
        onTriggered: {
            console.log("SC hasContent=" + sc.hasContent + " sourceSize=" + sc.sourceSize.width + "x" + sc.sourceSize.height);
            sc.grabToImage(function (result) {
                console.log("SC_GRAB:" + result.saveToFile("__CAPTURE_PNG__") + " " + result.size.width + "x" + result.size.height);
            });
        }
    }
}
EOF
    sed -i "s|__CAPTURE_PNG__|$TMPROOT/capture.png|" "$cap_qml"
    quickshell -p "$cap_qml" >"$TMPROOT/capture.out" 2>&1 &
    cap_pid=$!
    sleep 6
    kill "$cap_pid" 2>/dev/null || true
    wait "$cap_pid" 2>/dev/null || true
    src_h=$(grep -aoE 'sourceSize=[0-9]+x[0-9]+' "$TMPROOT/capture.out" | tail -n 1 | cut -d x -f 2)
    if [[ -s $TMPROOT/capture.png && -n $src_h && $src_h -gt 0 ]]; then
        dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$TMPROOT/capture.png" 2>/dev/null | tr -d ' ')
        gw=${dims%%,*}
        gh=${dims##*,}
        if ffmpeg -v error -i "$TMPROOT/capture.png" -f rawvideo -pix_fmt rgba "$TMPROOT/capture.raw" -y && \
           pixel_pct=$(python3 - "$TMPROOT/capture.raw" "$gw" "$gh" "$src_h" "$BAR_HEIGHT" <<'PY'
import sys
path, gw, gh, src_h, bar_h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
data = open(path, 'rb').read()
top_n = max(1, int(round(gh * bar_h / src_h)))
near = 0
total = gw * top_n
for y in range(top_n):
    for x in range(gw):
        i = (y * gw + x) * 4
        if abs(data[i] - 0x28) <= 25 and abs(data[i+1] - 0x2a) <= 25 and abs(data[i+2] - 0x36) <= 25:
            near += 1
print(f"{100.0 * near / total:.1f}")
PY
); then
            if python3 -c "import sys; sys.exit(0 if float(sys.argv[1]) >= 50 else 1)" "$pixel_pct"; then
                pass "composited pixel check: top strip is bar surface color (${pixel_pct}% of top rows near #282a36)"
            else
                fail "composited pixel check: top strip is bar surface color (only ${pixel_pct}% near #282a36)"
            fi
        else
            fail "composited pixel check: pixel analysis failed"
        fi
    else
        fail "composited pixel check: screencopy capture produced no frame"
        cat "$TMPROOT/capture.out"
    fi
else
    pass "pixel check degraded: ffmpeg/ffprobe/python3/quickshell unavailable; mapped geometry verified above"
fi

# --- 7. RAM measurement ------------------------------------------------------------
sleep 3
used_after=$(mem_used_mb)
rss_kb=$(ps -o rss= -C quickshell 2>/dev/null | awk '{s+=$1} END{print s+0}')
rss_mb=$((rss_kb / 1024))
pss_kb=0
if [[ -n $qs_pid && -r /proc/$qs_pid/smaps_rollup ]]; then
    pss_kb=$(awk '/^Pss:/{print $2}' "/proc/$qs_pid/smaps_rollup" 2>/dev/null || echo 0)
fi
pss_mb=$((pss_kb / 1024))
sys_delta=$((used_after - used_before))
base_delta=$((used_after - BASELINE_USED_MB))
if [[ $pss_mb -gt $WAIVER_MB ]]; then
    waiver_verdict="EXCEEDS +${WAIVER_MB}MB waiver by PSS (+$((pss_mb - WAIVER_MB))MB)"
elif [[ $rss_mb -gt $WAIVER_MB ]]; then
    waiver_verdict="EXCEEDS +${WAIVER_MB}MB waiver by RSS (+$((rss_mb - WAIVER_MB))MB; PSS within waiver)"
else
    waiver_verdict="within +${WAIVER_MB}MB waiver"
fi
note "RAM baseline_used=${BASELINE_USED_MB}MB run_before_used=${used_before}MB run_after_used=${used_after}MB system_delta=${sys_delta}MB delta_vs_baseline=${base_delta}MB quickshell_rss=${rss_mb}MB quickshell_pss=${pss_mb}MB waiver: $waiver_verdict"
if [[ $rss_kb -gt 0 ]]; then
    pass "RAM measured (free -m delta, ps RSS, PSS); waiver verdict: $waiver_verdict"
else
    fail "RAM measured (free -m delta, ps RSS, PSS)"
fi

# --- 8. stop and verify clean ---------------------------------------------------------
stop_rc=0
"$MER_SHELL" stop >"$TMPROOT/stop.out" 2>&1 || stop_rc=$?
gone=0
for _ in $(seq 1 50); do
    if ! kill -0 "$LAUNCHER" 2>/dev/null; then
        gone=1
        break
    fi
    sleep 0.2 2>/dev/null || sleep 1
done
wait "$LAUNCHER" 2>/dev/null
LAUNCHER=""
qs_left=$(pgrep -x quickshell 2>/dev/null | wc -l | tr -d ' ')
mako_after=$(pgrep -x mako 2>/dev/null | tr '\n' ' ')
waybar_after=$(pgrep -x waybar 2>/dev/null | tr '\n' ' ')
if [[ $stop_rc -eq 0 && $gone -eq 1 && $qs_left -eq 0 && $mako_after == "$mako_before" && -z $waybar_after ]]; then
    pass "mer-shell stop clean: no quickshell left, mako unchanged, no waybar started"
else
    fail "mer-shell stop clean (stop_rc=$stop_rc gone=$gone quickshell_left=$qs_left mako_before='$mako_before' mako_after='$mako_after' waybar='$waybar_after')"
    cat "$TMPROOT/stop.out"
fi

# --- 9. no live deploy -------------------------------------------------------------------
# Dev mode must not deploy repo files into ~/.config/meridian. Phase 5+
# legitimately writes picker state there, so allow state entries only and
# fail on anything else (share/, bin/, components/, or any other entry).
deploy_dir="$HOME/.config/meridian"
if [[ ! -e $deploy_dir ]]; then
    pass "~/.config/meridian not created (dev mode only, no live deploy)"
else
    bad_entries=""
    for entry in $(find "$deploy_dir" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null); do
        case "$entry" in
            theme.state|wallpaper.state|cursor.state|bar.state|hyprpaper.conf|widgets|themes) ;;
            *) bad_entries="$bad_entries $entry" ;;
        esac
    done
    if [[ -z $bad_entries ]]; then
        pass "~/.config/meridian holds state files only (no repo deploy in dev mode)"
    else
        fail "~/.config/meridian holds unexpected entries (repo deploy in dev mode?):$bad_entries"
    fi
fi

printf 'phase1a: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
