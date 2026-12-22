# Phase 2 — Notifications (dev mode, isolated-bus tested)

## What was built

- `share/quickshell/notify/Notify.qml` — `NotificationServer`
  (created at shell startup unless `MER_NO_NOTIFY=1`) claiming
  `org.freedesktop.Notifications`; lazy Toasts Loader inside.
- `share/quickshell/notify/Toasts.qml` — top-right toast stack
  (layer `Overlay`, namespace `meridian-toasts`, max 3 visible,
  click dismisses, auto-expire via the notification’s own
  `expireTimeout` or 5 s default). Theme tokens only; no
  `BackgroundEffect.blurRegion` (M3).
- `share/quickshell/shell.qml` — Notify component wired via an
  eager-at-startup Loader gated by `MER_NO_NOTIFY`.
- `bin/mer doctor` check #5 reconciled: OK only if owner is
  Meridian (quickshell+meridian cmdline), WARN if mako/other,
  WARN if no owner. `docs/vision.md` §8.1 line updated to match
  (WARN if no owner).
- `tests/phase2.sh` — isolated-bus happy/retry/disable, live-bus
  conflict, broken-toast isolation, phase1c+phase1a regressions.

API (Quickshell 0.3.2, probed before building):
`NotificationServer{keepOnReload,bodySupported,trackedNotifications}`
with `onNotification(Notification)`; `Notification{summary,body,
appName,urgency,expireTimeout,actions,tracked,expire(),dismiss(),
closed(reason)}`. Note: `trackedNotifications` did **not**
populate synchronously in probes, so Toasts keeps its own list.

## How to test safely (isolated bus)

Never steal the live name in tests. Pattern used by the test:

```sh
dbus-run-session -- bash -c '
  ~/meridian/bin/mer-shell & sleep 3
  busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
      org.freedesktop.DBus GetNameOwner s org.freedesktop.Notifications
  notify-send -t 8000 Test "isolated body"
  sleep 2; hyprctl layers | grep meridian-toasts
  ~/meridian/bin/mer-shell stop'
```

(Mako stays owner on the live bus throughout; the isolated bus
is a private `dbus-daemon` from `dbus-run-session`.)

## Live swap (human only — agent did not perform it)

1. Note mako pid: `pgrep -a mako`; confirm owner:
   `busctl --user status org.freedesktop.Notifications` (`Comm=mako`).
2. Stop mako: `pkill mako` (or your autostart manager’s stop).
3. Start Meridian shell with notify active (supervisor form):
   `MER_SUPERVISOR_LAUNCH_SHELL=1 ~/meridian/lib/mer-supervisor start`
   (already running in dev mode at time of writing).
4. Verify: `busctl --user status org.freedesktop.Notifications`
   → `Comm=quickshell`; `notify-send "Test" "Hello from Meridian"`
   → toast appears top-right.
5. `~/meridian/bin/mer doctor` → check #5 OK (Meridian).

Autostart line for the human in their Hyprland/mako bootstrap
(agent edited nothing): remove/disable the mako autostart entry,
keep the Meridian supervisor autostart.

## Rollback

```sh
# stop Meridian shell (or relaunch with MER_NO_NOTIFY=1)
~/meridian/bin/mer-shell stop   # supervisor: mer-supervisor stop
mako &                          # restart mako (your autostart command)
busctl --user status org.freedesktop.Notifications   # Comm=mako again
notify-send "Rollback" "mako is back"
```

Code rollback: `git checkout -- bin/mer share/quickshell/shell.qml docs/vision.md && rm -rf share/quickshell/notify tests/phase2.sh docs/phase2.md`

## Measured PSS

Baseline (given): ~128 MB. Isolated-bus measurements:
pre-toast PSS 115374 kB, toast-active PSS 127098 kB (~124 MiB),
toast layer `xywh: 1038 56 320 67`. Delta vs 128 MB baseline:
**within the +20 MB waiver** (toast activation adds ~11 MB over
pre-toast in that run; run-to-run PSS variance on this box is
±15 MB — see Phase 1a/1c notes).

## UNVERIFIED

- Live-session swap itself (mako stop → Meridian claim) — human step.
- Toast click-dismiss by real pointer input (logic wired, not clicked).
- Notification actions / inline reply / images / body markup
  (server advertises body support only; actions not rendered).
- `trackedNotifications` semantics beyond the probe observation
  noted above.
