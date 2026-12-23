# Phase 4b — Bluetooth bar module + dropdown panel (dev mode)

## What was built

- `share/quickshell/bt/Bt.qml` — eager watcher: native
  `Quickshell.Bluetooth` (`Bluetooth.defaultAdapter/devices`,
  event-driven bindings, no polling). If `MER_BTCTL=<path>` is
  set, a bluetoothctl backend is used instead (mock/tests; the
  only mode with a slow 15 s fallback refresh timer, documented
  in code). Exposes IpcHandler `meridian-bt`
  (`togglePanel`, `togglePower`, `status`).
- `share/quickshell/bt/BtPanel.qml` — lazy layer-shell panel
  (Overlay, click-away backdrop, Esc closes): header with power
  toggle + Scan, device list (name, short MAC, Connected/Paired),
  Connect/Disconnect per row, one-shot 20 s attempt timeout.
  No BackgroundEffect.blurRegion (M3).
- `share/quickshell/bar/Bar.qml` — BT placeholder replaced with
  real state (`Off` / connected alias truncated to 10 chars /
  `BT` / `n/a`); left-click opens panel, right-click toggles power.
- `share/quickshell/shell.qml` — Bt wired via Loader
  (`MER_NO_BT_PANEL=1` disables for tests/rollback).
- `tests/phase4b.sh` — 15 cases incl. mock state machine and a
  mock `MER_BTCTL` bluetoothctl script.

## Connect-path bugfix (stuck "Connecting...", fixed)

Cause: the panel’s attempt-completion `Connections` targeted
`attemptNetwork`, which was never assigned on activation, so
success/failure signals from the device were never handled and
only the timeout could clear state; there was also no
double-submit guard and no stale-object re-lookup guarantee.
Fix: `attemptNetwork` is assigned (after MAC re-lookup) on every
attempt from `activateDevice`, cleared in `finishAttempt`; the
panel handles `connectedChanged` and `stateChanged`
(Connected = success, Disconnected-without-connection = failure)
itself; one-shot 20 s timeout backstops it; clicks while
connecting are ignored and logged. Regression coverage: mock
state machine in `tests/phase4b.sh` (fail → retry succeeds,
double-submit guard, stale re-lookup, silent-attempt timeout).

## Measured PSS

Baseline ~137 MB; test-run PSS 127 MB. No fixed 4b waiver.

## UNVERIFIED

- Real connect/disconnect and power toggle against bluetoothd
  (tests are read-only on the live adapter; connect logic is
  mock-tested). Human steps: bar shows device state; click BT →
  panel; Connect/Disconnect a paired device; right-click toggles
  power; Esc closes.
- Panel visuals beyond layer geometry (no screenshot tool).
