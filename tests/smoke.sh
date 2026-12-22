#!/usr/bin/env bash
# Meridian Phase 0 smoke tests.
#
# Runs `mer --help`, stub help/invocation, `mer doctor`, `mer rescue
# --dry-run`, and supervisor start/status/stop. The supervisor test
# uses a temporary XDG_RUNTIME_DIR under /tmp so it never touches the
# live desktop session sockets. Prints PASS/FAIL per case and exits
# non-zero if any case FAILs.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MER="$ROOT/bin/mer"
SUP="$ROOT/lib/mer-supervisor"

PASS_N=0
FAIL_N=0
pass() { printf 'PASS %s\n' "$1"; PASS_N=$((PASS_N + 1)); }
fail() { printf 'FAIL %s\n' "$1"; FAIL_N=$((FAIL_N + 1)); }

have() { command -v "$1" >/dev/null 2>&1; }

TMPROOT=$(mktemp -d /tmp/mer-smoke.XXXXXXXXXX) || {
    printf 'FAIL setup: mktemp -d failed\n' >&2
    exit 1
}
SUP_LAUNCHER=""
SUP_XDG="$TMPROOT/xdg-supervisor"

cleanup() {
    if [[ -n $SUP_LAUNCHER ]] && kill -0 "$SUP_LAUNCHER" 2>/dev/null; then
        XDG_RUNTIME_DIR="$SUP_XDG" "$SUP" stop >/dev/null 2>&1 || true
        kill "$SUP_LAUNCHER" 2>/dev/null || true
        wait "$SUP_LAUNCHER" 2>/dev/null || true
    fi
    case $TMPROOT in
        /tmp/mer-smoke.*) rm -rf -- "$TMPROOT" ;;
    esac
}
trap cleanup EXIT

# --- 1. syntax -------------------------------------------------------------
syn_ok=1
for f in "$MER" "$SUP" "$ROOT/tests/smoke.sh"; do
    if ! bash -n "$f" 2>/dev/null; then
        syn_ok=0
    fi
done
if [[ $syn_ok -eq 1 ]]; then
    pass "bash -n bin/mer lib/mer-supervisor tests/smoke.sh"
else
    fail "bash -n bin/mer lib/mer-supervisor tests/smoke.sh"
fi

# --- 2. mer --help -----------------------------------------------------------
help_out=$("$MER" --help 2>&1)
help_rc=$?
help_ok=1
[[ $help_rc -eq 0 ]] || help_ok=0
for sub in update doctor theme scale lock rescue idle default; do
    printf '%s\n' "$help_out" | grep -qw "$sub" || help_ok=0
done
if [[ $help_ok -eq 1 ]]; then
    pass "mer --help lists all subcommands"
else
    fail "mer --help lists all subcommands (rc=$help_rc)"
fi

# --- 3. unknown subcommand ---------------------------------------------------
unk_err=$("$MER" definitely-not-a-subcommand 2>&1 >/dev/null)
unk_rc=$?
if [[ $unk_rc -ne 0 && -n $unk_err ]]; then
    pass "mer <unknown> exits non-zero with stderr message"
else
    fail "mer <unknown> exits non-zero with stderr message (rc=$unk_rc)"
fi

# --- 4. stub --help and stub invocation --------------------------------------
stub_ok=1
for sub in update theme scale lock idle default doctor rescue; do
    out=$("$MER" "$sub" --help 2>&1) || stub_ok=0
    printf '%s\n' "$out" | grep -q "Usage: mer $sub" || stub_ok=0
done
# lock is real since Phase 1c (invoking it bare would engage a lock
# or hyprlock), so it is excluded from the stub-invocation loop; its
# --help is still checked above.
for sub in update theme scale idle default; do
    out=$("$MER" "$sub" 2>&1) || stub_ok=0
    printf '%s\n' "$out" | grep -q "not implemented in Phase 0" || stub_ok=0
done
if [[ $stub_ok -eq 1 ]]; then
    pass "mer <subcommand> --help for all subcommands; stubs print 'not implemented in Phase 0' exit 0"
else
    fail "mer <subcommand> --help for all subcommands; stubs print 'not implemented in Phase 0' exit 0"
fi

# --- 5. rescue dry-run ---------------------------------------------------------
rescue_out=$("$MER" rescue --dry-run 2>&1)
rescue_rc=$?
if [[ $rescue_rc -eq 0 ]]; then
    pass "mer rescue --dry-run prints terminal that would launch (kitty -> foot -> alacritty)"
elif [[ $rescue_rc -eq 127 ]] && printf '%s' "$rescue_out" | grep -q "no terminal found"; then
    pass "mer rescue --dry-run reports no terminal available (degraded, rc=127)"
else
    fail "mer rescue --dry-run (rc=$rescue_rc: $rescue_out)"
fi

# --- 6. mer doctor (no live session, isolated env) -----------------------------
doctor_xdg="$TMPROOT/xdg-doctor"
mkdir -p -- "$doctor_xdg" "$TMPROOT/home"
doctor_out=$(env -i PATH="${PATH:-/usr/bin:/bin}" HOME="$TMPROOT/home" \
    XDG_RUNTIME_DIR="$doctor_xdg" "$MER" doctor 2>&1)
doctor_rc=$?
doctor_ok=1
[[ $doctor_rc -eq 0 ]] || doctor_ok=0
printf '%s\n' "$doctor_out" | grep -Eq '^(OK|WARN|FAIL) 1\. init' || doctor_ok=0
printf '%s\n' "$doctor_out" | grep -Eq '^(OK|WARN|FAIL) 6\. shell lock file' || doctor_ok=0
printf '%s\n' "$doctor_out" | grep -Eq '^(OK|WARN|FAIL) 10\. stale preview' || doctor_ok=0
printf '%s\n' "$doctor_out" | grep -q '^FAIL' && doctor_ok=0
if [[ $doctor_ok -eq 1 ]]; then
    pass "mer doctor in isolated no-session env (init/clI checks reported, no FAIL)"
else
    fail "mer doctor in isolated no-session env (rc=$doctor_rc)"
    printf '%s\n' "$doctor_out"
fi

# --- 7. supervisor start/status/stop in isolation ------------------------------
mkdir -p -- "$SUP_XDG"
sup_env() {
    env -u DBUS_SESSION_BUS_ADDRESS -u HYPRLAND_INSTANCE_SIGNATURE \
        XDG_RUNTIME_DIR="$SUP_XDG" \
        WAYLAND_DISPLAY=wayland-999 \
        MER_WAYLAND_WAIT_SECONDS=1 \
        MER_PLACEHOLDER_SLEEP=3600 \
        "$@"
}

sup_env "$SUP" start >"$TMPROOT/supervisor.out" 2>&1 &
SUP_LAUNCHER=$!

status_out=""
status_ok=0
for _ in $(seq 1 50); do
    if status_out=$(sup_env "$SUP" status 2>&1) && \
       printf '%s\n' "$status_out" | grep -q 'status=running'; then
        status_ok=1
        break
    fi
    kill -0 "$SUP_LAUNCHER" 2>/dev/null || break
    sleep 0.2 2>/dev/null || sleep 1
done
if [[ $status_ok -eq 1 ]]; then
    pass "mer-supervisor start (foreground, backgrounded by smoke) + status reports running pid"
else
    fail "mer-supervisor start + status (out: $status_out; log: $(cat "$TMPROOT/supervisor.out" 2>/dev/null))"
fi

# Duplicate start must be refused via flock.
dup_out=$(sup_env "$SUP" start 2>&1)
dup_rc=$?
if [[ $dup_rc -ne 0 ]]; then
    pass "mer-supervisor second start refused (flock single instance, rc=$dup_rc)"
else
    fail "mer-supervisor second start refused (rc=0)"
fi

stop_out=$(sup_env "$SUP" stop 2>&1)
stop_rc=$?
launcher_gone=0
for _ in $(seq 1 50); do
    if ! kill -0 "$SUP_LAUNCHER" 2>/dev/null; then
        launcher_gone=1
        break
    fi
    sleep 0.2 2>/dev/null || sleep 1
done
wait "$SUP_LAUNCHER" 2>/dev/null
SUP_LAUNCHER=""

after_out=$(sup_env "$SUP" status 2>&1)
after_rc=$?
if [[ $stop_rc -eq 0 && $launcher_gone -eq 1 && $after_rc -ne 0 ]]; then
    pass "mer-supervisor stop signals foreground supervisor; status then reports not running"
else
    fail "mer-supervisor stop (stop_rc=$stop_rc gone=$launcher_gone status_rc=$after_rc out: $stop_out / $after_out)"
fi

# --- 8. no meridian quickshell was started -------------------------------------
if have pgrep; then
    qs_out=$(pgrep -af quickshell 2>/dev/null || true)
    if printf '%s\n' "$qs_out" | grep -qi meridian; then
        fail "no meridian quickshell process started by Phase 0"
    else
        pass "no meridian quickshell process started by Phase 0"
    fi
else
    pass "pgrep unavailable; quickshell check skipped"
fi

printf 'smoke: %d passed, %d failed\n' "$PASS_N" "$FAIL_N"
[[ $FAIL_N -eq 0 ]]
