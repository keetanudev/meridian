# Phase 4c — Power panel (battery, profiles, brightness, volume)

## What was built

- `share/quickshell/power/Power.qml` — eager watcher: battery
  from sysfs via a 15 s `cat` refresh (FileView watch proved
  stale on this build — documented fallback; `MER_POWERSUPPLY_DIR`
  override for mocks), Pipewire default sink volume (same source
  as the OSD), brightness/profiles via Process commands refreshed
  on panel open and after actions. `meridian-power` IpcHandler:
  `togglePanel`, `status`, plus `setBrightness`/`setProfile`/
  `setVolume` (used by tests). Shell gated by `MER_NO_POWER_PANEL=1`.
- `share/quickshell/power/PowerPanel.qml` — lazy layer-shell
  panel (Overlay, click-away backdrop, Esc closes): battery row,
  power-profile pills (hidden with note when unavailable),
  brightness slider (disabled with note when unavailable),
  volume slider bound two-way to `defaultAudioSink.audio.volume`
  (moving it also triggers the Phase 3 OSD — expected).
- `share/quickshell/power/SliderRow.qml` — shared custom slider
  (no QtQuick.Controls).
- `share/quickshell/bar/Bar.qml` — BAT placeholder replaced with
  real `batText` (`42%`, `67%+` when charging, `n/a`); click opens
  the Power panel. VOL/PWR remain placeholders.
- `share/quickshell/shell.qml` — Power Loader wiring + bar
  bindings/signals.
- `tests/phase4c.sh` — focused suite (13 cases; per direction,
  only phase1a regression was re-run, not the full chain).

Env overrides (mocks): `MER_POWERSUPPLY_DIR`,
`MER_BRIGHTNESSCTL`, `MER_POWERPROFILESCTL`.

## How to use

Click the battery % in the bar → panel: profile pills apply via
`powerprofilesctl set`, brightness slider applies via
`brightnessctl set`, volume slider writes the Pipewire sink
volume directly. Right side of the bar otherwise unchanged.

## Rollback

```sh
MER_NO_POWER_PANEL=1 ~/meridian/bin/mer-shell   # runtime disable
# code rollback:
git -C ~/meridian checkout -- share/quickshell/shell.qml share/quickshell/bar/Bar.qml
rm -rf ~/meridian/share/quickshell/power ~/meridian/tests/phase4c.sh ~/meridian/docs/phase4c.md
```

## Measured PSS

134 MB vs ~137 MB baseline → **−3 MB delta** (no fixed 4c waiver;
lazy panel, watcher bindings only).

## UNVERIFIED

- Slider drag interactions with a real pointer (logic tested via
  IPC/mock paths; drag math is simple MouseArea geometry).
- Brightness/profile application on real hardware (mock scripts
  only in tests; live brightness/profile/volume read paths were
  only read, volume written via IPC test then restored).
- `powerprofilesctl` absent on this box — pills show the
  unavailable note live; set path exercised via mock only.
- Full regression chain (phase4b/4a/3/2/1c) not re-run this pass
  per focused-testing direction; phase1a (bar/shell) re-run green.
