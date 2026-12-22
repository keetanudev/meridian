# Phase 3 — Volume OSD (dev mode)

## What was built

- `share/quickshell/osd/Osd.qml` — eager watcher: `PwObjectTracker`
  on `Pipewire.defaultAudioSink`, `Connections` on
  `audio.volumesChanged`/`mutedChanged` → `showOsd()`. Native
  Pipewire path (no shell-outs, no polling).
- `share/quickshell/osd/OsdSurface.qml` — lazily created surface:
  top-center (margin below bar), 280×12, no pill beyond the track,
  no text/icon. Solid `Theme.textColor` fill, muted = 35% opacity.
  Exponential chase: 220 ms OutExpo width animation (sanctioned
  M13 OSD exception; opacity 200 ms OutCubic). Auto-hide 1.6 s →
  `visible=false` (fully unmapped; no residual layer surface).
- `share/quickshell/shell.qml` — Osd wired via Loader
  (`MER_NO_OSD=1` disables watcher+ surface entirely).
- `tests/phase3.sh` — happy/burst/mute/reload/isolation cases
  with screencopy pixel checks; live volume is changed briefly
  via wpctl and always restored (trap).

Probe (before building): `Quickshell.Services.Pipewire` types in
`quickshell-service-pipewire.qmltypes` — singleton `Pipewire`
(`ready`, `defaultAudioSink`), `PwObjectTracker`, node `.audio`
(`volume`/`muted`, `volumesChanged`/`mutedChanged`). Empirical
probe confirmed live signals (0.46→0.52→mute→unmute→restore).

## How to use

Just change the volume (media keys / `wpctl set-volume
@DEFAULT_AUDIO_SINK@ 0.1+` / `wpctl set-mute @DEFAULT_AUDIO_SINK@
toggle`): the thin bar appears top-center, chases the new level,
and unmaps after ~1.6 s. No CLI needed (native watcher), so
`mer osd` was skipped per plan. Brightness OSD is a follow-up
(no native brightness-change signal without polling).

## Rollback

```sh
# runtime: restart shell without OSD
MER_NO_OSD=1 ~/meridian/bin/mer-shell   # or supervisor with the env set
# code rollback:
git -C ~/meridian checkout -- share/quickshell/shell.qml
rm -rf ~/meridian/share/quickshell/osd ~/meridian/tests/phase3.sh ~/meridian/docs/phase3.md
```

## Measured PSS

Baseline (given): ~128 MB. Test-run PSS 136–137 MB →
**delta +8…9 MB, within the +15 MB waiver**. (Run-to-run PSS
variance on this box remains ±15 MB; see prior phase notes.)

## UNVERIFIED

- Visual smoothness of the chase on the physical screen
  (pixel checks prove fill level/state, not motion feel).
- Volume >100% (fill clamps at full; hardware >1.0 behaviour
  not separately verified).
- Brightness OSD (not built; needs an event source that isn’t
  polling).
- Note: at time of writing the live notification owner was
  mako again (session churn from parallel work); the QS server
  re-claims the name when the current owner unregisters
  (observed QS retry log), independent of this phase.
