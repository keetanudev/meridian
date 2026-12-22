# Phase 1c — Lock surface (WlSessionLock, dev mode)

## What was built

- `share/quickshell/lock/Lock.qml` — `WlSessionLock` wrapper +
  `PamContext` + screen-gate retry + engage/status functions.
  `locked` is set true only from `engageNow()` after the screen
  gate passes; set false only after `PamResult.Success` (M4
  ordering). No `BackgroundEffect.blurRegion` anywhere (M3).
- `share/quickshell/lock/LockUi.qml` — lock UI content: large
  clock, date, password field (plain `TextInput`, no
  QtQuick.Controls), failure/message text. Theme tokens only.
- `share/quickshell/lock/pam/meridian` — user-owned PAM service
  file. `PamContext` is configured with `config = "meridian"` and
  `configDirectory = Quickshell.shellDir + "/lock/pam"` (dev path:
  `~/meridian/share/quickshell/lock/pam/meridian`; deployed later
  to `~/.config/meridian/pam/meridian`). `/etc/pam.d` is never
  edited. `user` comes from `Quickshell.env("USER")`.
- `share/quickshell/shell.qml` — lock module integrated as a
  **lazily activated** Loader (`active = false` until first
  engage; failure-isolated from the Bar, M16). IPC handler lives
  here so idle cost stays at Phase 1a level.
- `bin/mer lock` — real subcommand: flock
  `$XDG_RUNTIME_DIR/mer-lock.lock` (refuses if held), IPC engage
  via `quickshell ipc --pid <shellpid> call meridian-lock engage`,
  poll `status()` until locked, stay foreground until unlocked,
  exit 0 only after a real lock+unlock. Falls back to `hyprlock`
  (exec) if the shell is absent/fails/times out. Provisional
  Phase 1c IPC (D-Bus name is OQ1, pending approval).
- `tests/phase1c.sh` — 18 cases, never engages a real lock.
- `tests/smoke.sh` — `lock` removed from the Phase 0 stub-invocation
  loop only (invoking it bare would now really lock); `--help`
  still checked.

## How to use (first real lock — human only)

The agent never engaged a real session lock. To do the first one:

```sh
# 1. bar/shell running (already relaunched for you, or start it):
~/meridian/bin/mer-shell &        # or under the supervisor with
                                  # MER_SUPERVISOR_LAUNCH_SHELL=1
quickshell ipc --pid $(cat "$XDG_RUNTIME_DIR/meridian-shell.pid") \
    call meridian-lock status     # expect: unlocked

# 2. sanity: what would happen, without locking:
~/meridian/bin/mer lock --dry-run

# 3. real lock:
~/meridian/bin/mer lock
# type your password in the QML lock UI; correct password unlocks.

# Optional bind — add ONE line to ~/.config/hypr/bindings.lua
# yourself (agent did not edit it; syntax matches existing lines):
#   safe_bind(mainMod .. " + L", hl.dsp.exec_cmd("/home/ved/meridian/bin/mer lock"))
```

⚠️ **Fallback warning:** `hyprlock` is **not installed on this
machine** (`command -v hyprlock` fails). If the QML lock fails to
engage, `mer lock` currently exits 127 with a clear error and the
session stays unlocked — safe, but there is no fallback lock until
hyprlock is installed (human decision; agent may not run pacman).

## If the lock misbehaves (rescue)

Under `ext-session-lock`, if the lock client dies while locked,
the session stays locked behind a solid color. Escape routes:

1. Correct password in the QML UI (normal unlock).
2. TTY: `Ctrl+Alt+F2`, log in, then `pkill -f shell.qml` or
   `pkill quickshell`, and/or `loginctl unlock-session`.
3. `hyprctl dispatch exit` from a TTY shell (ends the session).
4. `mer rescue` remains a standalone terminal launcher
   (kitty → foot → alacritty, verified zero quickshell references
   in `cmd_rescue`) and never depends on the QML shell.

## Rollback

```sh
# stop the shell first
~/meridian/bin/mer-shell stop || true
git -C ~/meridian checkout -- bin/mer tests/smoke.sh share/quickshell/shell.qml
rm -rf ~/meridian/share/quickshell/lock \
       ~/meridian/tests/phase1c.sh ~/meridian/docs/phase1c.md
```

## Measured RAM

PSS (vision §10 method) with the lock module idle/lazy: test run
132 MB → delta **+24 MB vs the 108 MB Phase 1a baseline, within
the +28 MB waiver**. Settled manual samples ranged ~107–140 MB
across runs/ages (shared-page accounting variance); the waiver
verdict is therefore **holds on the test measurement, borderline
given variance** — re-measure clean before Phase 2. Locked-state
PSS (surfaces created) is **UNVERIFIED** (never locked by agent).

## Retry bugfix (wrong-password wedge, fixed)

Bug: after one wrong password, correct passwords never unlocked.
Root cause (Lock.qml pre-fix): the non-Success branch of
`onCompleted` only set `authFailed` — the spent PamContext was
reused with no fresh conversation, the retry submit called
`start()`+`respond()` synchronously before any PAM prompt
(response lost), and the password field stayed disabled because
`responseRequired` was false on the spent context.

Fix (Lock.qml/LockUi.qml only): on any non-Success completion or
PAM error, `restartPam()` starts a fresh conversation (verified
on QS 0.3.2: `start()` after completion returns true and yields a
new `completed`); submitted passwords are queued until
`onPamMessage(responseRequired)` delivers them via `respond()`;
the field is enabled whenever a submit can be queued; M4 ordering
unchanged (unlock only in the Success branch), M3 unchanged (no
blurRegion). Regression: `tests/phase1c.sh` drives a mock PAM
conversation Failed → restart → Success and asserts fresh start,
queued respond, and the Success branch.

Note: `tests/phase1a.sh` now derives expected bar height from
`theme.qml` (`barHeight` token, currently 24 after the scale
work) instead of a hardcoded 28.

## Focus bugfix (field accepted no input, fixed)

Bug: lock surface mapped but the password field never kept
keyboard focus — typing did nothing. Cause (LockUi.qml pre-fix):
the only focus request was a single `forceActiveFocus()` in
`Component.onCompleted` (at surface creation, before the
compositor grants keyboard focus on WlSessionLock surfaces —
the QS/Omarchy focus-drop pattern), and the field was
`enabled: false` whenever PAM was active with no prompt
outstanding (including every restart gap), which drops
`activeFocus` permanently since re-enabling does not restore it.

Fix (LockUi.qml only; PAM logic untouched): field is now always
`enabled: true` with `readOnly` while authenticating, `focus:
true` on the input, `onActiveFocusChanged` re-asserts via
`Qt.callLater`, and a self-healing guard Timer (120 ms) retries
`forceActiveFocus()` while visible, not authenticating, and
unfocused — armed on completion, visibility change, and
authenticating transitions. Regression coverage in
`tests/phase1c.sh`: mock focus test asserts initial focus,
guard re-acquire after simulated loss, focus retention through
the authenticating gap (enabled+readOnly), and re-acquire after
the next prompt. Real lock-surface focus granting is still
**UNVERIFIED** until the human’s real lock test.

## Failure-delay fix (slow "Authentication failed")

Cause: `pam_unix.so` failure delay — `/etc/login.defs` has
`FAIL_DELAY 3`, and the user-owned service had no `nodelay`
option. No QML timers exist in the submit/failure path (only the
500 ms engage gate, 120 ms focus guard, 1 s clock).

Fix: `nodelay` added to the `pam_unix.so` auth line in
`lock/pam/meridian` (verified supported: pam_unix man page +
module strings on this system; `/etc/login.defs` untouched).
`LockUi` now shows “Authenticating...” from submit until
completion (field readOnly while awaiting), and submits while
authenticating are ignored in both LockUi (`awaitingResult`) and
Lock.qml (`authInFlight`) — never queued or responded twice.
Regression: mock slow-failure harness in `tests/phase1c.sh`
asserts the awaiting state during the wait, the double-submit
guard, and return to prompting after failure.

## UNVERIFIED

- First real lock/unlock on the live session (human does this).
- PAM authentication against the real `pam/meridian` service
  (PamContext constructed and configured; `start()`/`respond()`
  never driven to a real PAM verdict by the agent).
- `hyprlock` fallback against a real hyprlock binary — not
  installed here; tested only against a mock (exit 0 propagated,
  exit 3 propagated, never exit 0 on failure).
- Locked-state PSS/RAM and multi-monitor lock surfaces.
- Screen gate primary path (`Quickshell.screens.length > 0`)
  was not observed > 0 on this build in probes; gate falls back
  to the Bar window’s populated `screen` (documented in
  Lock.qml). The retry/fail-closed path was code-reviewed, not
  exercised to a real engage.
