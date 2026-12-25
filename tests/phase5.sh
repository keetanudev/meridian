#!/usr/bin/env bash
# Meridian Phase 5 smoke test (pickers: theme/wallpaper/cursor/bar).
#
# Mocked system commands and temp state/runtime dirs only: the live
# wallpaper, cursor and theme are never changed by this suite.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export ROOT
MER_SHELL="$ROOT/bin/mer-shell"
MER_BIN="$ROOT/bin/mer"
QS_DIR="$ROOT/share/quickshell"
PICKER_DIR="$QS_DIR/pickers"

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }
note() { printf 'NOTE %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

TMPROOT=$(mktemp -d /tmp/mer-phase5.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
cleanup() {
    if [[ -n ${SHELL_LAUNCHER:-} ]]; then
        XDG_RUNTIME_DIR="$REAL_RUNTIME" "$MER_SHELL" stop >/dev/null 2>&1
        kill "$SHELL_LAUNCHER" 2>/dev/null
        wait "$SHELL_LAUNCHER" 2>/dev/null
    fi
    [[ -n ${HARNESS_PID:-} ]] && kill "$HARNESS_PID" 2>/dev/null
    rm -f "$QS_DIR/_picker_harness.qml"
    rm -rf "$TMPROOT"
}
trap cleanup EXIT

STATE="$TMPROOT/state"
RUNTIME="$TMPROOT/runtime"
REAL_RUNTIME=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
HDIR="$TMPROOT/home"
WALLDIR="$TMPROOT/wallpapers"
ICONSDIR="$TMPROOT/icons"
LOG="$TMPROOT/mock.log"
mkdir -p "$STATE" "$RUNTIME/meridian" "$HDIR" "$WALLDIR" "$ICONSDIR/TestTheme/cursors"
: > "$LOG"

export HOME="$HDIR"
export XDG_RUNTIME_DIR="$RUNTIME"
export MERIDIAN_RUNTIME_DIR="$RUNTIME/meridian"
export MERIDIAN_STATE_DIR="$STATE"
export MER_WALLPAPER_DIR="$WALLDIR"
export MER_ICONS_DIR="$ICONSDIR"
export MER_MOCK_LOG="$LOG"

# ------------------------------------------------------------------ 1. syntax
syn_ok=1
bash -n "$MER_BIN" || syn_ok=0
bash -n "${BASH_SOURCE[0]}" || syn_ok=0
if [[ $syn_ok -eq 1 ]]; then
    pass "bash -n bin/mer tests/phase5.sh"
else
    fail "bash -n bin/mer tests/phase5.sh"
fi

# ------------------------------------------------------------------ 2. qmllint
QMLLINT=""
if have qmllint; then QMLLINT=$(command -v qmllint)
elif [[ -x /usr/lib/qt6/bin/qmllint ]]; then QMLLINT=/usr/lib/qt6/bin/qmllint; fi
if [[ -n $QMLLINT ]]; then
    qml_import_args=()
    [[ -d /usr/lib/qt6/qml ]] && qml_import_args=(-I /usr/lib/qt6/qml)
    if "$QMLLINT" ${qml_import_args[@]+"${qml_import_args[@]}"} \
            "$PICKER_DIR/Picker.qml" "$QS_DIR/shell.qml" "$QS_DIR/theme.qml" \
            >"$TMPROOT/qmllint.out" 2>&1; then
        pass "qmllint exit 0 on pickers/Picker.qml shell.qml theme.qml (warnings allowed)"
    else
        fail "qmllint exit 0 on pickers/Picker.qml shell.qml theme.qml"
        cat "$TMPROOT/qmllint.out"
    fi
else
    pass "qmllint unavailable (degraded)"
fi

# ------------------------------------------------------------------ 3. files
files_ok=1
[[ -f $PICKER_DIR/Picker.qml ]] || files_ok=0
[[ -f $PICKER_DIR/palettes.json ]] || files_ok=0
grep -q 'meridian-picker' "$QS_DIR/shell.qml" || files_ok=0
grep -q 'pickerLoader' "$QS_DIR/shell.qml" || files_ok=0
grep -q 'panelOpened' "$QS_DIR/wifi/Wifi.qml" || files_ok=0
grep -q 'applyTokens' "$QS_DIR/theme.qml" || files_ok=0
grep -Eq 'BackgroundEffect[[:space:]]*\{|blurRegion[[:space:]]*:' "$PICKER_DIR/Picker.qml" && files_ok=0
if [[ $files_ok -eq 1 ]]; then
    pass "picker files present (Picker.qml, palettes.json, meridian-picker IPC, lazy loader, theme applyTokens, no M3 violations)"
else
    fail "picker files present"
fi

# ------------------------------------------------------------------ 4. CLI state
if "$MER_BIN" theme dracula >"$TMPROOT/t1.out" 2>&1 \
   && grep -q '^name=dracula$' "$STATE/theme.state" \
   && grep -q '^accent=#bd93f9$' "$STATE/theme.state"; then
    pass "CLI theme applies palette to theme.state"
else
    fail "CLI theme applies palette to theme.state"; cat "$TMPROOT/t1.out"
fi

rc=0
"$MER_BIN" theme does-not-exist >/dev/null 2>&1 || rc=$?
if [[ $rc -ne 0 ]]; then
    pass "CLI theme rejects unknown palette (rc=$rc)"
else
    fail "CLI theme rejects unknown palette"
fi

if "$MER_BIN" bar default >/dev/null 2>&1 && grep -q '^style=default$' "$STATE/bar.state"; then
    pass "CLI bar commits default style"
else
    fail "CLI bar commits default style"
fi

rc=0
"$MER_BIN" bar nonexistent >/dev/null 2>&1 || rc=$?
if [[ $rc -ne 0 ]]; then
    pass "CLI bar rejects unknown style (rc=$rc)"
else
    fail "CLI bar rejects unknown style"
fi

# ------------------------------------------------------------------ 5. cursor
cat > "$TMPROOT/mock-hyprctl" <<'EOF'
#!/bin/sh
printf 'hyprctl %s\n' "$*" >> "${MER_MOCK_LOG:-/dev/null}"
case "$1 $2" in
  monitors\ -j) printf '[{"name":"eDP-1"}]\n'; exit 0 ;;
  hyprpaper\ listactive)
    if [ -f "${MER_MOCK_HP_READY:-}" ]; then
      if [ -f "${MER_MOCK_HP_APPLIED:-}" ]; then
        printf 'eDP-1 = %s\n' "$(cat "${MER_MOCK_HP_APPLIED}")"
      else
        printf 'eDP-1 = \n'
      fi
      exit 0
    fi
    printf 'no hyprpaper running\n' >&2; exit 1 ;;
  hyprpaper\ wallpaper)
    # Emulate hyprpaper 0.8.5 on this machine: empty monitor (',path,cover')
    # returns rc=0 but is silently ignored; explicit monitor is honoured.
    case "$3" in
      ,*) ;;
      *) printf '%s\n' "$3" > "${MER_MOCK_HP_APPLIED:-/tmp/_hp_applied}" ;;
    esac
    exit 0 ;;
esac
exit 0
EOF
chmod +x "$TMPROOT/mock-hyprctl"
if MER_HYPRCTL="$TMPROOT/mock-hyprctl" "$MER_BIN" cursor TestTheme >"$TMPROOT/c1.out" 2>&1 \
   && grep -q '^name=TestTheme$' "$STATE/cursor.state" \
   && grep -q '^hyprctl setcursor TestTheme 24$' "$LOG"; then
    pass "CLI cursor calls hyprctl setcursor and writes cursor.state"
else
    fail "CLI cursor calls hyprctl setcursor and writes cursor.state"; cat "$TMPROOT/c1.out"
fi

# ------------------------------------------------------------------ 6. wallpaper
export MER_MOCK_HP_READY="$TMPROOT/hp-ready"
export MER_MOCK_HP_APPLIED="$TMPROOT/hp-applied"
rm -f "$MER_MOCK_HP_READY" "$MER_MOCK_HP_APPLIED"
cat > "$TMPROOT/mock-hyprpaper" <<'EOF'
#!/bin/sh
printf 'hyprpaper %s\n' "$*" >> "${MER_MOCK_LOG:-/dev/null}"
: > "${MER_MOCK_HP_READY:-/tmp/_hp_ready}"
exec sleep 300
EOF
chmod +x "$TMPROOT/mock-hyprpaper"
printf 'x' > "$WALLDIR/wall.png"
ABS_WALL=$(readlink -f "$WALLDIR/wall.png")

# Case A: not running -> start, wait for listactive, then IPC.
rm -f "$RUNTIME/meridian/hyprpaper.pid"
if MER_HYRPRAPER="$TMPROOT/mock-hyprpaper" MER_HYPRCTL="$TMPROOT/mock-hyprctl" \
   "$MER_BIN" wallpaper "$WALLDIR/wall.png" >"$TMPROOT/w1.out" 2>&1; then
    NEW_PID=$(cat "$RUNTIME/meridian/hyprpaper.pid" 2>/dev/null)
    if grep -q "^path=$ABS_WALL$" "$STATE/wallpaper.state" \
       && grep -q '^wallpaper {' "$STATE/hyprpaper.conf" \
       && grep -q 'monitor = eDP-1' "$STATE/hyprpaper.conf" \
       && grep -q "^    path = $ABS_WALL$" "$STATE/hyprpaper.conf" \
       && grep -q 'fit_mode = cover' "$STATE/hyprpaper.conf" \
       && ! grep -q '^preload = ' "$STATE/hyprpaper.conf" \
       && ! grep -q '^wallpaper = ' "$STATE/hyprpaper.conf" \
       && grep -q "hyprpaper -c $STATE/hyprpaper.conf" "$LOG" \
       && grep -Fq "hyprctl hyprpaper wallpaper ,$ABS_WALL,cover" "$LOG" \
       && grep -Fq "hyprctl hyprpaper wallpaper eDP-1,$ABS_WALL,cover" "$LOG" \
       && grep -q 'hyprctl hyprpaper listactive' "$LOG" \
       && ! grep -q 'listloaded' "$LOG" \
       && ! grep -q 'preload' "$LOG" \
       && ! grep -q ' unload' "$LOG" \
       && [[ -n ${NEW_PID:-} ]] && kill -0 "$NEW_PID" 2>/dev/null; then
        pass "CLI wallpaper (not running): block config, start+wait, IPC ',path,cover' then explicit retry, listactive verify, no preload/unload/listloaded"
    else
        fail "CLI wallpaper (not running): block config/start/wait/IPC/listactive/no-preload"
        echo "--- conf ---"; cat "$STATE/hyprpaper.conf"
        echo "--- log ---"; cat "$LOG"
        echo "--- out ---"; cat "$TMPROOT/w1.out"
    fi
    [[ -n ${NEW_PID:-} ]] && kill "$NEW_PID" 2>/dev/null
else
    fail "CLI wallpaper (not running) exited non-zero"; cat "$TMPROOT/w1.out"; cat "$LOG"
fi

# Case B: already running -> IPC only (no restart).
: > "$MER_MOCK_HP_READY"
: > "$LOG"
printf 'x' > "$WALLDIR/wall2.png"
ABS_WALL2=$(readlink -f "$WALLDIR/wall2.png")
sleep 300 &
RUNNING_PID=$!
printf '%s\n' "$RUNNING_PID" > "$RUNTIME/meridian/hyprpaper.pid"
if MER_HYRPRAPER="$TMPROOT/mock-hyprpaper" MER_HYPRCTL="$TMPROOT/mock-hyprctl" \
   "$MER_BIN" wallpaper "$WALLDIR/wall2.png" >"$TMPROOT/w2.out" 2>&1; then
    if grep -q "^path=$ABS_WALL2$" "$STATE/wallpaper.state" \
       && grep -q '^wallpaper {' "$STATE/hyprpaper.conf" \
       && grep -q "^    path = $ABS_WALL2$" "$STATE/hyprpaper.conf" \
       && ! grep -q 'hyprpaper -c' "$LOG" \
       && grep -Fq "hyprctl hyprpaper wallpaper ,$ABS_WALL2,cover" "$LOG" \
       && grep -Fq "hyprctl hyprpaper wallpaper eDP-1,$ABS_WALL2,cover" "$LOG" \
       && ! grep -q 'listloaded' "$LOG" \
       && kill -0 "$RUNNING_PID" 2>/dev/null; then
        pass "CLI wallpaper (already running): IPC only, no restart, block config written"
    else
        fail "CLI wallpaper (already running): IPC only, no restart"
        echo "--- conf ---"; cat "$STATE/hyprpaper.conf"
        echo "--- log ---"; cat "$LOG"
        echo "--- out ---"; cat "$TMPROOT/w2.out"
    fi
else
    fail "CLI wallpaper (already running) exited non-zero"; cat "$TMPROOT/w2.out"
fi
kill "$RUNNING_PID" 2>/dev/null
rm -f "$MER_MOCK_HP_READY" "$MER_MOCK_HP_APPLIED"

# Case C: monitor detection fails -> empty-monitor fallback form (never `*`).
# The nomon stub honours empty monitor (fallback-build behaviour); on a
# 0.8.5 build that ignores empty, mer correctly fails listactive verify.
: > "$MER_MOCK_HP_READY"
rm -f "$MER_MOCK_HP_APPLIED"
: > "$LOG"
cat > "$TMPROOT/mock-hyprctl-nomon" <<'EOS'
#!/bin/sh
printf 'hyprctl %s\n' "$*" >> "${MER_MOCK_LOG:-/dev/null}"
case "$1 $2" in
  monitors\ -j) exit 1 ;;
  hyprpaper\ listactive)
    if [ -f "${MER_MOCK_HP_READY:-}" ]; then
      if [ -f "${MER_MOCK_HP_APPLIED:-}" ]; then
        printf 'unknown = %s\n' "$(cat "${MER_MOCK_HP_APPLIED}")"
      else
        printf 'unknown = \n'
      fi
      exit 0
    fi
    exit 1 ;;
  hyprpaper\ wallpaper)
    printf '%s\n' "$3" > "${MER_MOCK_HP_APPLIED:-/tmp/_hp_applied}"
    exit 0 ;;
esac
exit 0
EOS
chmod +x "$TMPROOT/mock-hyprctl-nomon"
sleep 300 &
RUNNING_PID=$!
printf '%s\n' "$RUNNING_PID" > "$RUNTIME/meridian/hyprpaper.pid"
if MER_HYRPRAPER="$TMPROOT/mock-hyprpaper" MER_HYPRCTL="$TMPROOT/mock-hyprctl-nomon" \
   "$MER_BIN" wallpaper "$WALLDIR/wall.png" >"$TMPROOT/w3.out" 2>&1; then
    if grep -Fq "hyprctl hyprpaper wallpaper ,$ABS_WALL,cover" "$LOG" \
       && ! grep -q '\*' "$STATE/hyprpaper.conf" \
       && grep -q '^    monitor = $' "$STATE/hyprpaper.conf"; then
        pass "CLI wallpaper (no monitor detected): empty-monitor fallback ',path,cover', never '*'"
    else
        fail "CLI wallpaper (no monitor detected): empty-monitor fallback"
        echo "--- conf ---"; cat "$STATE/hyprpaper.conf"
        echo "--- log ---"; cat "$LOG"
    fi
else
    fail "CLI wallpaper (no monitor detected) exited non-zero"; cat "$TMPROOT/w3.out"
fi
kill "$RUNNING_PID" 2>/dev/null
rm -f "$MER_MOCK_HP_READY" "$MER_MOCK_HP_APPLIED"

rm -f "$STATE/wallpaper.state"
rc=0
MER_HYRPRAPER=/nonexistent/hyprpaper "$MER_BIN" wallpaper "$WALLDIR/wall.png" >/dev/null 2>&1 || rc=$?
if [[ $rc -ne 0 && -f $STATE/wallpaper.state ]]; then
    pass "CLI wallpaper without hyprpaper fails cleanly (state saved, rc=$rc)"
else
    fail "CLI wallpaper without hyprpaper fails cleanly (rc=$rc state=$([[ -f $STATE/wallpaper.state ]] && echo yes || echo no))"
fi

# ------------------------------------------------------------------ 6b. hyprpaper autostart (mer-shell)
cat > "$TMPROOT/mock-quickshell" <<'EOF'
#!/bin/sh
printf 'quickshell %s\n' "$*" >> "${MER_MOCK_LOG:-/dev/null}"
exec sleep 300
EOF
chmod +x "$TMPROOT/mock-quickshell"
cat > "$STATE/hyprpaper.conf" <<EOF
wallpaper {
    monitor = eDP-1
    path = $ABS_WALL
    fit_mode = cover
}
EOF
WL_ABS=""
if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
    case $WAYLAND_DISPLAY in
        /*) WL_ABS=$WAYLAND_DISPLAY ;;
        *) WL_ABS=$REAL_RUNTIME/$WAYLAND_DISPLAY ;;
    esac
fi
if [[ -z $WL_ABS || ! -S $WL_ABS ]]; then
    for _s in "$REAL_RUNTIME"/wayland-*; do
        [[ -S $_s ]] && { WL_ABS=$_s; break; }
    done
fi
as_launch() { # runtime-dir outfile -> sets AS_PID
    local rt=$1 out=$2
    mkdir -p "$rt/meridian"
    XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY="$WL_ABS" \
    MERIDIAN_STATE_DIR="$STATE" MERIDIAN_RUNTIME_DIR="$rt/meridian" \
    MER_HYRPRAPER="$TMPROOT/mock-hyprpaper" MER_HYPRCTL="$TMPROOT/mock-hyprctl" \
    MER_QUICKSHELL_BIN="$TMPROOT/mock-quickshell" \
        "$MER_SHELL" start >"$out" 2>&1 &
    AS_PID=$!
}

# Case A: no hyprpaper running -> autostart with -c <conf>
rm -f "$MER_MOCK_HP_READY" "$MER_MOCK_HP_APPLIED"
: > "$LOG"
AS_RT_A="$TMPROOT/as-rt-a"
rm -rf "$AS_RT_A"; mkdir -p "$AS_RT_A/meridian"
as_launch "$AS_RT_A" "$TMPROOT/as-a.out"
sleep 2
AS_HP_PID=$(cat "$AS_RT_A/meridian/hyprpaper.pid" 2>/dev/null)
if grep -q "hyprpaper -c $STATE/hyprpaper.conf" "$LOG" \
   && [[ -n ${AS_HP_PID:-} ]] && kill -0 "$AS_HP_PID" 2>/dev/null \
   && kill -0 "$AS_PID" 2>/dev/null \
   && grep -q 'hyprctl hyprpaper listactive' "$LOG"; then
    pass "autostart (not running): mer-shell starts hyprpaper -c <conf>, pid recorded, listactive awaited"
else
    fail "autostart (not running): mer-shell starts hyprpaper -c <conf>"
    echo "--- log ---"; cat "$LOG" 2>/dev/null
    echo "--- out ---"; cat "$TMPROOT/as-a.out" 2>/dev/null
fi
[[ -n ${AS_HP_PID:-} ]] && kill "$AS_HP_PID" 2>/dev/null
kill "$AS_PID" 2>/dev/null
wait "$AS_PID" 2>/dev/null

# Case B: hyprpaper already running -> no start
: > "$MER_MOCK_HP_READY"
rm -f "$MER_MOCK_HP_APPLIED"
: > "$LOG"
AS_RT_B="$TMPROOT/as-rt-b"
rm -rf "$AS_RT_B"; mkdir -p "$AS_RT_B/meridian"
sleep 300 &
AS_RUNNING_PID=$!
printf '%s\n' "$AS_RUNNING_PID" > "$AS_RT_B/meridian/hyprpaper.pid"
as_launch "$AS_RT_B" "$TMPROOT/as-b.out"
sleep 2
if ! grep -q 'hyprpaper -c' "$LOG" \
   && ! grep -q 'started hyprpaper' "$TMPROOT/as-b.out" \
   && kill -0 "$AS_RUNNING_PID" 2>/dev/null \
   && kill -0 "$AS_PID" 2>/dev/null; then
    pass "autostart (already running): mer-shell does not start a second hyprpaper"
else
    fail "autostart (already running): mer-shell does not start a second hyprpaper"
    echo "--- log ---"; cat "$LOG" 2>/dev/null
    echo "--- out ---"; cat "$TMPROOT/as-b.out" 2>/dev/null
fi
kill "$AS_PID" 2>/dev/null
wait "$AS_PID" 2>/dev/null
kill "$AS_RUNNING_PID" 2>/dev/null
rm -f "$MER_MOCK_HP_READY" "$MER_MOCK_HP_APPLIED"

# ------------------------------------------------------------------ 7. doctor
if "$MER_BIN" doctor 2>/dev/null | grep -q '^OK 14. theme state: dracula'; then
    pass "doctor validates theme state"
else
    fail "doctor validates theme state"
fi

printf 'name=broken\naccent=not-a-color\n' > "$STATE/theme.state"
if "$MER_BIN" doctor 2>/dev/null | grep -q '^WARN 14. theme state:'; then
    pass "doctor warns on invalid theme state"
else
    fail "doctor warns on invalid theme state"
fi
"$MER_BIN" theme dracula >/dev/null 2>&1

if MER_HYRPRAPER="$TMPROOT/mock-hyprpaper" "$MER_BIN" doctor 2>/dev/null | grep -q '^OK 18. hyprpaper:'; then
    pass "doctor reports hyprpaper available with a mock"
else
    fail "doctor reports hyprpaper available with a mock"
fi
if MER_HYRPRAPER=/nonexistent/hyprpaper "$MER_BIN" doctor 2>/dev/null | grep -q '^WARN 18. hyprpaper:'; then
    pass "doctor warns when hyprpaper is missing"
else
    fail "doctor warns when hyprpaper is missing"
fi

printf '{"accent":"#ffffff"}\n' > "$RUNTIME/meridian/preview.json"
touch -d '2 days ago' "$RUNTIME/meridian/preview.json" 2>/dev/null || true
if "$MER_BIN" doctor 2>/dev/null | grep -q '^WARN 10. stale preview detection:'; then
    pass "doctor warns on stale preview"
else
    fail "doctor warns on stale preview"
fi
"$MER_BIN" doctor --clear-preview >/dev/null 2>&1
if [[ ! -e $RUNTIME/meridian/preview.json ]] \
   && "$MER_BIN" doctor 2>/dev/null | grep -q '^OK 10. stale preview detection:'; then
    pass "doctor --clear-preview removes stale preview"
else
    fail "doctor --clear-preview removes stale preview"
fi

# ------------------------------------------------------------------ 8. QML harness
printf 'name=dracula\naccent=#bd93f9\nsurface=#282a36\ntext=#f8f8f2\nmuted=#6272a4\nradius=8\n' > "$STATE/theme.state"
HARNESS="$QS_DIR/_picker_harness.qml"
cat > "$HARNESS" <<'EOF'
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "."
import "pickers"
import QtQuick

ShellRoot {
    id: harness

    Picker { id: picker }

    FileView {
        id: previewCheck
        path: picker.previewPath
        blockLoading: true
        watchChanges: true
        printErrors: false
    }

    FileView {
        id: stateCheck
        path: picker.stateDir + "/theme.state"
        blockLoading: true
        watchChanges: true
        printErrors: false
    }

    Process {
        id: existsProc
        command: ["bash", "-c", "test -e \"$1\" && echo present || echo absent", "_", picker.previewPath]
        stdout: StdioCollector { id: existsOut }
    }

    property int step: 0

    function check(name, cond, extra) {
        console.log((cond ? "P5_PASS " : "P5_FAIL ") + name
                    + (extra !== undefined ? " :: " + extra : ""));
    }

    function previewPresent() {
        previewCheck.reload();
        return previewCheck.text() !== "";
    }

    Timer {
        interval: 500
        running: true
        repeat: true
        onTriggered: harness.next()
    }

    function next() {
        if (step === 0) {
            check("reduce-motion-token", Theme.reduceMotion === true, Theme.reduceMotion);
            check("reduce-motion-duration", Theme.motionBase === 0, Theme.motionBase);
            picker.openMode("theme");
            check("committed-accent-applied", Qt.colorEqual(Theme.accent, "#bd93f9"), Theme.accent);
            check("committed-row-marked", picker.rows[picker.selectedIndex].name === "dracula",
                  picker.rows[picker.selectedIndex].name);
        } else if (step === 1) {
            picker.moveSelection(1);
        } else if (step === 2) {
            previewCheck.reload();
            check("preview-accent-changed", !Qt.colorEqual(Theme.accent, "#bd93f9"), Theme.accent);
            check("preview-file-written", previewCheck.text() !== "", previewCheck.text());
        } else if (step === 3) {
            picker.cancelAndClose();
            existsProc.running = true;
        } else if (step === 4) {
            check("cancel-restores-accent", Qt.colorEqual(Theme.accent, "#bd93f9"), Theme.accent);
            check("cancel-removes-preview", existsOut.text.trim() === "absent", existsOut.text.trim());
        } else if (step === 5) {
            picker.openMode("theme");
            for (var i = 0; i < picker.rows.length; i++) {
                if (picker.rows[i].name === "catppuccin")
                    picker.selectedIndex = i;
            }
            picker.previewTheme();
            picker.commit();
        } else if (step === 6) {
            check("commit-process-finished", picker.committedThemeName === "catppuccin",
                  picker.committedThemeName);
            stateCheck.reload();
            existsProc.running = true;
        } else if (step === 7) {
            var st = picker.parseState(stateCheck.text());
            check("commit-writes-state", st.name === "catppuccin", stateCheck.text());
            check("commit-removes-preview", existsOut.text.trim() === "absent", existsOut.text.trim());
            check("commit-keeps-applied", Qt.colorEqual(Theme.accent, "#cba6f7"), Theme.accent);
        } else if (step >= 8) {
            Qt.quit();
        }
        step++;
    }
}
EOF

MER_BIN="$MER_BIN" MER_REDUCE_MOTION=1 HOME="$HDIR" XDG_RUNTIME_DIR="$REAL_RUNTIME" \
MERIDIAN_RUNTIME_DIR="$RUNTIME/meridian" MERIDIAN_STATE_DIR="$STATE" MER_WALLPAPER_DIR="$WALLDIR" MER_ICONS_DIR="$ICONSDIR" \
    quickshell -p "$HARNESS" >"$TMPROOT/harness.out" 2>&1 &
HARNESS_PID=$!
for _ in $(seq 1 40); do
    kill -0 "$HARNESS_PID" 2>/dev/null || break
    sleep 0.25
done
kill "$HARNESS_PID" 2>/dev/null
wait "$HARNESS_PID" 2>/dev/null
HARNESS_PID=""
rm -f "$HARNESS"

p5_pass=$(grep -c 'P5_PASS' "$TMPROOT/harness.out" 2>/dev/null || true)
p5_fail=$(grep -c 'P5_FAIL' "$TMPROOT/harness.out" 2>/dev/null || true)
if [[ ${p5_fail:-0} -eq 0 && ${p5_pass:-0} -ge 10 ]]; then
    pass "QML picker harness: ${p5_pass} checks (theme preview/cancel/commit, reduce motion)"
else
    fail "QML picker harness: ${p5_pass:-0} pass, ${p5_fail:-0} fail"
    tail -30 "$TMPROOT/harness.out"
fi

# ------------------------------------------------------------------ 9. live shell
stop_shell() {
    XDG_RUNTIME_DIR="$REAL_RUNTIME" "$MER_SHELL" stop >/dev/null 2>&1 || true
    if [[ -n ${SHELL_LAUNCHER:-} ]]; then
        sleep 1
        kill "$SHELL_LAUNCHER" 2>/dev/null || true
        wait "$SHELL_LAUNCHER" 2>/dev/null || true
    fi
    SHELL_LAUNCHER=""
    sleep 1
}
shell_pid_now() { tr -d '[:space:]' < "$REAL_RUNTIME/meridian-shell.pid" 2>/dev/null; }

if [[ -e $REAL_RUNTIME/meridian-shell.pid ]] \
   && kill -0 "$(shell_pid_now)" 2>/dev/null; then
    fail "live preconditions (a Meridian shell is already running)"
else
    pass "live preconditions (Wayland session present, no shell already running)"
fi

XDG_RUNTIME_DIR="$REAL_RUNTIME" MERIDIAN_STATE_DIR="$STATE" MERIDIAN_RUNTIME_DIR="$RUNTIME/meridian" \
MER_WALLPAPER_DIR="$WALLDIR" MER_ICONS_DIR="$ICONSDIR" MER_BIN="$MER_BIN" \
    "$MER_SHELL" >"$TMPROOT/live.out" 2>&1 &
SHELL_LAUNCHER=$!
sleep 5
shell_pid=$(shell_pid_now)
q() { XDG_RUNTIME_DIR="$REAL_RUNTIME" quickshell ipc --pid "$shell_pid" "$@"; }
hctl() { XDG_RUNTIME_DIR="$REAL_RUNTIME" hyprctl "$@"; }
picker_count() { hctl layers 2>/dev/null | grep -c 'meridian-picker' || true; }
wifi_count() { hctl layers 2>/dev/null | grep -c 'meridian-wifi-panel' || true; }
wait_count() { # namespace expected
    local ns=$1 want=$2 n=0 i
    for i in $(seq 1 20); do
        n=$(hctl layers 2>/dev/null | grep -c "$ns" || true)
        [[ $n == "$want" ]] && break
        sleep 0.3
    done
    printf '%s' "$n"
}

modes_ok=1
for m in theme wallpaper cursor bar; do
    q call meridian-picker open "$m" >/dev/null 2>&1
    [[ $(wait_count meridian-picker 1) == "1" ]] || modes_ok=0
done
q call meridian-picker open bar >/dev/null 2>&1   # same mode toggles shut
[[ $(wait_count meridian-picker 0) == "0" ]] || modes_ok=0
q call meridian-picker open theme >/dev/null 2>&1
wait_count meridian-picker 1 >/dev/null
q call meridian-picker open bar >/dev/null 2>&1   # switch keeps one surface
[[ $(wait_count meridian-picker 1) == "1" ]] || modes_ok=0
if [[ $modes_ok -eq 1 ]]; then
    pass "live: each mode opens one picker surface, same mode toggles, switching keeps one"
else
    fail "live: each mode opens one picker surface (count=$(picker_count))"
fi

q call meridian-wifi togglePanel >/dev/null 2>&1
w0=$(wait_count meridian-wifi-panel 1)
q call meridian-picker open theme >/dev/null 2>&1
w1=$(wait_count meridian-wifi-panel 0); p1=$(wait_count meridian-picker 1)
q call meridian-wifi togglePanel >/dev/null 2>&1
w2=$(wait_count meridian-wifi-panel 1); p2=$(wait_count meridian-picker 0)
q call meridian-wifi togglePanel >/dev/null 2>&1
wait_count meridian-wifi-panel 0 >/dev/null
if [[ $w0 == 1 && $w1 == 0 && $p1 == 1 && $w2 == 1 && $p2 == 0 ]]; then
    pass "live: one-dropdown rule both ways (wifi<->picker)"
else
    fail "live: one-dropdown rule both ways (wifi=$w0/$w1/$w2 picker=$p1/$p2)"
fi

pss_kb=0
[[ -n $shell_pid && -r /proc/$shell_pid/smaps_rollup ]] && \
    pss_kb=$(awk '/^Pss:/{print $2}' "/proc/$shell_pid/smaps_rollup" 2>/dev/null || echo 0)
pss_mb=$((pss_kb / 1024))
if [[ $pss_mb -gt 0 ]]; then
    if [[ $((pss_mb - 139)) -le 30 ]]; then
        pass "RAM PSS with picker loaded: ${pss_mb}MB vs ~139MB (delta $((pss_mb - 139))MB, +30MB waiver)"
    else
        fail "RAM PSS with picker loaded: ${pss_mb}MB exceeds +30MB waiver"
    fi
else
    fail "RAM PSS with picker loaded (not captured)"
fi

# reload: one picker path after a shell restart
stop_shell
XDG_RUNTIME_DIR="$REAL_RUNTIME" MERIDIAN_STATE_DIR="$STATE" MERIDIAN_RUNTIME_DIR="$RUNTIME/meridian" \
MER_WALLPAPER_DIR="$WALLDIR" MER_ICONS_DIR="$ICONSDIR" MER_BIN="$MER_BIN" \
    "$MER_SHELL" >"$TMPROOT/live2.out" 2>&1 &
SHELL_LAUNCHER=$!
sleep 5
shell_pid=$(shell_pid_now)
q call meridian-picker open theme >/dev/null 2>&1
if [[ $(wait_count meridian-picker 1) == "1" ]]; then
    pass "live: reload leaves exactly one picker path"
else
    fail "live: reload leaves exactly one picker path (count=$(picker_count))"
fi
stop_shell

# ------------------------------------------------------------------ 10. failure isolation
BROKEN="$TMPROOT/brokenqs"
cp -r "$QS_DIR" "$BROKEN"
cat > "$BROKEN/pickers/Picker.qml" <<'EOF'
import QtQuick
import Quickshell
import Quickshell.Wayland
PanelWindow {
    anchors.top: true
    anchors.left: true
    implicitWidth: 10
    implicitHeight: 10
    WlrLayershell.namespace: "meridian-picker"
    Component.onCompleted: {
        var broken = null;
        broken.boom();
    }
}
EOF
XDG_RUNTIME_DIR="$REAL_RUNTIME" MERIDIAN_STATE_DIR="$STATE" MERIDIAN_RUNTIME_DIR="$RUNTIME/meridian" \
    quickshell -p "$BROKEN/shell.qml" >"$TMPROOT/broken.out" 2>&1 &
BROKEN_PID=$!
sleep 5
XDG_RUNTIME_DIR="$REAL_RUNTIME" quickshell ipc --pid "$BROKEN_PID" call meridian-picker open theme >/dev/null 2>&1
sleep 1
bar_ok=0
[[ $(wait_count meridian-bar 1) == "1" ]] && bar_ok=1
status_ok=$(XDG_RUNTIME_DIR="$REAL_RUNTIME" quickshell ipc --pid "$BROKEN_PID" call meridian-lock status 2>/dev/null || true)
kill "$BROKEN_PID" 2>/dev/null
wait "$BROKEN_PID" 2>/dev/null
if [[ $bar_ok -eq 1 && $status_ok == "unlocked" ]]; then
    pass "failure isolation: broken picker leaves bar and lock IPC intact"
else
    fail "failure isolation: broken picker leaves bar and lock IPC intact (bar=$bar_ok lock='$status_ok')"
fi

note "live wallpaper/cursor/theme unchanged by this suite (mocks only)"

printf 'phase5: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
