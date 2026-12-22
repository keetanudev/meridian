# Phase 4a — Wi-Fi bar module + dropdown panel (dev mode)

## What was built

- `share/quickshell/wifi/Wifi.qml` — eager watcher (created at
  shell startup): binds `Quickshell.Networking` device/network
  state, coordinates the lazy panel, exposes `meridian-wifi`
  IpcHandler (`togglePanel`, `toggleRadio`, `status`). No polling
  timers (R7): all state is event-driven from NetworkManager
  signals.
- `share/quickshell/wifi/WifiPanel.qml` — lazy layer-shell overlay
  panel (full-screen transparent backdrop for click-away, card
  under the bar right cluster, `exclusiveZone: 0`, Overlay layer,
  `keyboardFocus: OnDemand` for Esc). Radio toggle, network list
  (SSID/signal/security), connected marker, connect/disconnect,
  in-panel password entry with error state, refresh.
- `share/quickshell/bar/Bar.qml` — Wi-Fi placeholder replaced with
  a real state label (`wifiText`/`wifiConnected` properties; click
  opens panel, right-click toggles radio). BT/VOL/BAT/PWR remain
  placeholders.
- `share/quickshell/shell.qml` — `wifiLoader` (eager watcher, gated
  by `MER_NO_WIFI_PANEL`), bar signal connections.
- `tests/phase4a.sh` — 15 cases; `docs/phase4a.md` (this file).

## Data path chosen

**Native `Quickshell.Networking`** (from
`/usr/lib/qt6/qml/Quickshell/Networking/quickshell-network.qmltypes`):
singleton `Networking{devices, wifiEnabled (writable), wifiHardwareEnabled,
connectivity}`, `NetworkDevice{type, networks, connected, state, disconnect()}`,
`WifiDevice{scannerEnabled (writable), mode}`, `WifiNetwork{signalStrength,
security, connect(), connectWithPsk(psk), connectionFailed(reason)}`,
`WifiSecurityType{Open, Wpa2Psk, Sae, ...}`, `ConnectionFailReason{...}`.
Chosen over nmcli because it is event-driven (no polling), supports
PSK connect natively, and keeps one QML process. nmcli is used in
tests only, read-only.

## How to use

- Bar shows connected SSID (`bold`, text color), `WiFi` when on but
  not connected, `WiFi Off` when the radio is off, `n/a` if the
  device is missing.
- Left-click the Wi-Fi label: open/close the panel.
- Right-click: toggle the Wi-Fi radio.
- In the panel: click `On/Off` for radio, `Refresh` to rescan,
  `Connect` on a network (secured ones ask for a password inline),
  `Disconnect` on the connected one; Esc or click-away closes.

## Rollback

```sh
# runtime: restart the shell without the Wi-Fi module
MER_NO_WIFI_PANEL=1 ~/meridian/bin/mer-shell
# code rollback:
git -C ~/meridian checkout -- share/quickshell/shell.qml share/quickshell/bar/Bar.qml
rm -rf ~/meridian/share/quickshell/wifi ~/meridian/tests/phase4a.sh ~/meridian/docs/phase4a.md
```

## Measured PSS

Baseline ~137 MB; test-run PSS 139 MB → **+2 MB** (no fixed 4a
waiver; lazy panel keeps idle cost near zero). Panel-open cost is
included in the toggle/reload cases rather than sampled
separately.

## Connect-path bugfix (stuck "Connecting...", fixed)

Cause: (1) `connectWithPsk` was called for OWE/enterprise security where
Quickshell silently does nothing; (2) open-network attempts set
selectedNetwork=null, so `connectionFailed`/`connectedChanged` were
never handled; (3) no timeout; (4) stale WifiNetwork references; (5)
no double-submit guard; (6) NoSecrets/WifiAuthTimeout not mapped.

Fix (WifiPanel.qml): security-aware connect (Open/Owe/unknown ->
connect(); WpaPsk/Wpa2Psk/Sae -> known? connect() first : prompt;
enterprise -> "Enterprise Wi-Fi unsupported in v0.1"), per-attempt
one-shot 25s timeout, all ConnectionFailReason values mapped
(NoSecrets/WifiAuthTimeout -> "Wrong password" + prompt reopened),
SSID re-lookup before every attempt, one in-flight attempt per SSID.
Saved-PSK overwrite: connectWithPsk writes the new PSK over the
stored one (Quickshell behaviour), so retry with a corrected password
works without Forget.

## UNVERIFIED

- Real connect / wrong-password against NetworkManager (wlan0 was
  unavailable, radio soft-blocked during the work, and no test SSID
  was usable): the connect path is mock-tested only
  (`MOCK_CONNECT_ATTEMPT:1 pw=wrongpw` → error shown, responsive →
  retry `pw=correct` → connected). Human steps below cover the real
  path.
- Panel visual details on screen (pixel-level only via layer
  presence/geometry, no screenshot tool installed).
- Esc key handling with real keyboard focus (Shortcut wired;
  layer keyboardFocus OnDemand verified present, keypress not
  simulated).
