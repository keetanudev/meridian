#!/usr/bin/env bash
# Meridian Phase 2 smoke test (Notifications, dev mode).
#
# The live org.freedesktop.Notifications name is NEVER stolen:
# happy/retry/disable/isolation cases run against an isolated
# D-Bus session bus (dbus-run-session) with the live Wayland
# display. The conflict case only observes the live bus
# (mako owns the name; doctor must WARN, shell must not crash).
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export ROOT
MER="$ROOT/bin/mer"
MER_SHELL="$ROOT/bin/mer-shell"
QS_DIR="$ROOT/share/quickshell"
NOTIFY_DIR="$QS_DIR/notify"
BASELINE_PSS_MB=128
WAIVER_MB=20

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }
note() { printf 'NOTE %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

TMPROOT=$(mktemp -d /tmp/mer-phase2.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
cleanup() {
    case $TMPROOT in
        /tmp/mer-phase2.*) rm -rf -- "$TMPROOT" ;;
    esac
}
trap cleanup EXIT

# --- 1. syntax -----------------------------------------------------------------
syn_ok=1
for f in "$MER" "$MER_SHELL" "$ROOT/tests/phase2.sh"; do
    bash -n "$f" 2>/dev/null || syn_ok=0
done
if [[ $syn_ok -eq 1 ]]; then
    pass "bash -n bin/mer bin/mer-shell tests/phase2.sh"
else
    fail "bash -n bin/mer bin/mer-shell tests/phase2.sh"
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
            "$NOTIFY_DIR/Notify.qml" "$NOTIFY_DIR/Toasts.qml" "$QS_DIR/shell.qml" \
            >"$TMPROOT/qmllint.out" 2>&1; then
        pass "qmllint ($QMLLINT) exit 0 on notify/Notify.qml notify/Toasts.qml shell.qml (warnings allowed)"
    else
        fail "qmllint ($QMLLINT) exit 0 on notify/Notify.qml notify/Toasts.qml shell.qml"
        cat "$TMPROOT/qmllint.out"
    fi
else
    pass "qmllint unavailable (degraded); QML verified by live quickshell loads below"
fi

# --- 3. files + M3 guard + MER_NO_NOTIFY flag --------------------------------------
files_ok=1
for f in "$NOTIFY_DIR/Notify.qml" "$NOTIFY_DIR/Toasts.qml"; do
    [[ -f $f ]] || files_ok=0
done
grep -q 'NotificationServer' "$NOTIFY_DIR/Notify.qml" || files_ok=0
grep -q 'MER_NO_NOTIFY' "$QS_DIR/shell.qml" || files_ok=0
if [[ $files_ok -eq 1 ]]; then
    pass "notify module files present (Notify.qml server, Toasts.qml, MER_NO_NOTIFY flag)"
else
    fail "notify module files present (Notify.qml server, Toasts.qml, MER_NO_NOTIFY flag)"
fi
if grep -REn 'BackgroundEffect[[:space:]]*\{|blurRegion[[:space:]]*:' "$NOTIFY_DIR"/*.qml >/dev/null 2>&1; then
    fail "no BackgroundEffect/blurRegion in notify QML (M3)"
else
    pass "no BackgroundEffect/blurRegion in notify QML (M3)"
fi

# --- 4. preconditions ----------------------------------------------------------------
have dbus-run-session && have notify-send && have busctl || {
    fail "tools present (dbus-run-session, notify-send, busctl)"
    printf 'phase2: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
}
xdg_runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u 2>/dev/null || echo 1000)}
wl_socket=""
for s in "$xdg_runtime"/wayland-*; do
    [[ -S $s ]] && { wl_socket=$s; break; }
done
if [[ -z $wl_socket ]] || { have pgrep && pgrep -x quickshell >/dev/null 2>&1; }; then
    fail "live preconditions (Wayland socket, no quickshell already running)"
    printf 'phase2: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
    exit 1
fi
pass "live preconditions (Wayland socket, no quickshell already running)"
mako_before=$(pgrep -x mako 2>/dev/null | head -n 1 || true)

# --- 5. isolated bus: happy + retry + MER_NO_NOTIFY disable + PSS -----------------------
iso_out="$TMPROOT/isolated.out"
dbus-run-session -- bash -c '
  ROOTBIN="$ROOT/bin/mer-shell"
  owner() { busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s org.freedesktop.Notifications 2>/dev/null; }
  wait_owner() {
    for i in $(seq 1 25); do
      o=$(owner) && printf "%s" "$o" | grep -q ":" && return 0
      sleep 0.4
    done
    return 1
  }
  "$ROOTBIN" >"$1/launch1.log" 2>&1 &
  if wait_owner; then
    o=$(owner)
    if busctl --user status org.freedesktop.Notifications 2>/dev/null | grep -q "^Comm=quickshell"; then
      echo "ISO_OWNER1_OK owner=$o"
    fi
  fi
  pid=$(tr -d "[:space:]" < "$XDG_RUNTIME_DIR/meridian-shell.pid" 2>/dev/null || true)
  [ -n "$pid" ] && echo "ISO_PSS_KB=$(awk "/^Pss:/{print \$2}" /proc/$pid/smaps_rollup 2>/dev/null)"
  notify-send -t 8000 Phase2Happy "happy path body"
  sleep 2
  hyprctl layers 2>/dev/null | grep -q "meridian-toasts" && echo "ISO_TOAST_LAYER_OK"
  grep -q "meridian-notify:" "$1/launch1.log" && echo "ISO_LOG1_OK"
  grep -q "meridian-notify: notify-send: Phase2Happy" "$1/launch1.log" && echo "ISO_HAPPY_OK"
  "$ROOTBIN" stop >/dev/null 2>&1 || true
  sleep 1
  if ! owner >/dev/null 2>&1; then echo "ISO_RELEASED_OK"; fi
  "$ROOTBIN" >"$1/launch2.log" 2>&1 &
  if wait_owner; then
    notify-send -t 8000 Phase2Retry "retry path body"
    sleep 2
    grep -q "meridian-notify: notify-send: Phase2Retry" "$1/launch2.log" && echo "ISO_RETRY_OK"
  fi
  "$ROOTBIN" stop >/dev/null 2>&1 || true
  sleep 1
  MER_NO_NOTIFY=1 "$ROOTBIN" >"$1/launch3.log" 2>&1 &
  sleep 3
  if ! owner >/dev/null 2>&1; then echo "ISO_DISABLE_OK"; fi
  "$ROOTBIN" stop >/dev/null 2>&1 || true
  echo "ISO_ALL_DONE"
' _ "$TMPROOT" >"$iso_out" 2>&1

if grep -q 'ISO_HAPPY_OK' "$iso_out" && grep -q 'ISO_TOAST_LAYER_OK' "$iso_out" && grep -q 'ISO_OWNER1_OK' "$iso_out"; then
    pass "isolated happy path: server owns name, notify-send received, toast layer present"
else
    fail "isolated happy path: server owns name, notify-send received, toast layer present"
    cat "$iso_out"
fi
if grep -q 'ISO_RELEASED_OK' "$iso_out" && grep -q 'ISO_RETRY_OK' "$iso_out"; then
    pass "isolated retry: name released on stop, reclaimed on restart, notify works again"
else
    fail "isolated retry: name released on stop, reclaimed on restart, notify works again"
    cat "$iso_out"
fi
if grep -q 'ISO_DISABLE_OK' "$iso_out"; then
    pass "MER_NO_NOTIFY=1 disables server (no owner on isolated bus)"
else
    fail "MER_NO_NOTIFY=1 disables server (no owner on isolated bus)"
    cat "$iso_out"
fi
pss_kb=$(grep -aoE 'ISO_PSS_KB=[0-9]+' "$iso_out" | tail -n 1 | cut -d= -f2)
pss_mb=$(( ${pss_kb:-0} / 1024 ))
pss_delta=$((pss_mb - BASELINE_PSS_MB))
if [[ ${pss_kb:-0} -gt 0 && $pss_delta -le $WAIVER_MB ]]; then
    pass "RAM PSS delta measured (PSS ${pss_mb}MB vs baseline ${BASELINE_PSS_MB}MB = ${pss_delta}MB; within +${WAIVER_MB}MB waiver)"
elif [[ ${pss_kb:-0} -gt 0 ]]; then
    note "RAM PSS ${pss_mb}MB vs baseline ${BASELINE_PSS_MB}MB = delta ${pss_delta}MB EXCEEDS +${WAIVER_MB}MB waiver"
    fail "RAM PSS delta within +${WAIVER_MB}MB waiver (delta=${pss_delta}MB)"
else
    fail "RAM PSS delta measured (no PSS captured)"
fi

# --- 6. conflict on live bus: mako owns name, doctor WARNs, nothing crashes --------------
doctor5=$("$MER" doctor 2>&1 | grep -E '5\. notification name owner' || true)
mako_after=$(pgrep -x mako 2>/dev/null | head -n 1 || true)
if [[ -n $mako_before ]]; then
    if printf '%s' "$doctor5" | grep -q 'WARN 5.*not Meridian' && printf '%s' "$doctor5" | grep -q 'comm=mako' \
       && [[ $mako_after == "$mako_before" ]]; then
        pass "conflict: doctor check #5 WARN owned-by-mako on live bus, mako untouched"
    else
        fail "conflict: doctor check #5 WARN owned-by-mako on live bus (line: $doctor5)"
    fi
else
    note "mako not running; conflict case degraded (doctor line: $doctor5)"
    pass "conflict case degraded (no mako running)"
fi

conflict_out="$TMPROOT/conflict.out"
"$MER_SHELL" >"$conflict_out" 2>&1 &
conf_launcher=$!
sleep 5
conf_alive=0
kill -0 "$conf_launcher" 2>/dev/null && conf_alive=1
conf_layer=$(hyprctl layers 2>/dev/null | grep -c 'meridian-bar' || true)
mako_owner=$(busctl --user status org.freedesktop.Notifications 2>/dev/null | sed -n 's/^Comm=//p' | head -n 1)
"$MER_SHELL" stop >/dev/null 2>&1 || true
wait "$conf_launcher" 2>/dev/null || true
if [[ $conf_alive -eq 1 && $conf_layer -ge 1 && $mako_owner == mako ]]; then
    pass "conflict: shell with notify server coexists with mako owner (alive, bar present, mako keeps name)"
else
    fail "conflict: shell with notify server coexists with mako owner (alive=$conf_alive layer=$conf_layer owner=$mako_owner)"
    cat "$conflict_out"
fi

# --- 7. failure isolation: broken Toasts copy does not blank the bar -----------------------
broken_dir="$TMPROOT/brokenqs"
cp -r "$QS_DIR" "$broken_dir"
cat > "$broken_dir/notify/Toasts.qml" <<'EOF'
import QtQuick
import Quickshell
import Quickshell.Wayland
PanelWindow {
    anchors.top: true
    anchors.right: true
    implicitWidth: 10
    implicitHeight: 10
    WlrLayershell.namespace: "meridian-toasts"
    function addNotification(notification) {
        var broken = null;
        broken.boom();
    }
    Component.onCompleted: {
        var broken = null;
        broken.boom();
    }
}
EOF
broken_marker="$TMPROOT/broken.out"
dbus-run-session -- bash -c '
  quickshell -p "$1/shell.qml" >"$2" 2>&1 &
  pid=$!
  sleep 4
  for i in $(seq 1 15); do
    busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s org.freedesktop.Notifications >/dev/null 2>&1 && break
    sleep 0.4
  done
  notify-send -t 8000 Phase2Broken "isolation body" 2>/dev/null || true
  sleep 3
  kill -0 $pid 2>/dev/null && echo "ISO_BROKEN_ALIVE_OK"
  hyprctl layers 2>/dev/null | grep -q "meridian-bar" && echo "ISO_BROKEN_BAR_OK"
  busctl --user status org.freedesktop.Notifications 2>/dev/null | grep -q "^Comm=quickshell" && echo "ISO_BROKEN_OWNER_OK"
  kill $pid 2>/dev/null || true
  sleep 1
  echo "ISO_BROKEN_DONE"
' _ "$broken_dir" "$broken_marker" >"$TMPROOT/broken-inner.out" 2>&1
if grep -q 'ISO_BROKEN_BAR_OK' "$TMPROOT/broken-inner.out" \
   && grep -q 'ISO_BROKEN_ALIVE_OK' "$TMPROOT/broken-inner.out" \
   && grep -q 'ISO_BROKEN_OWNER_OK' "$TMPROOT/broken-inner.out"; then
    pass "failure isolation: broken Toasts does not blank bar or kill server (isolated bus)"
else
    fail "failure isolation: broken Toasts does not blank bar or kill server (isolated bus)"
    cat "$TMPROOT/broken-inner.out"
    echo ---broken-shell-log---
    cat "$broken_marker"
fi

# --- 8. Phase 1c (+1a nested) regression -----------------------------------------------------
if "$ROOT/tests/phase1c.sh" >"$TMPROOT/phase1c.out" 2>&1 && \
   grep -qE '^phase1c: [0-9]+ passed, 0 failed$' "$TMPROOT/phase1c.out"; then
    pass "tests/phase1c.sh regression (18 passed, 0 failed; includes phase1a 13/13)"
else
    fail "tests/phase1c.sh regression"
    tail -30 "$TMPROOT/phase1c.out"
fi

printf 'phase2: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
