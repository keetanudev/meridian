# Phase 1a — Bar (dev mode)

## What was built

- `share/quickshell/shell.qml` — entry point: one layer-shell
  `PanelWindow` (top, full width, layer `Top`, namespace
  `meridian-bar`), height/exclusive zone from `Theme.barHeight` (28).
- `share/quickshell/bar/Bar.qml` — the Bar only (no notifications,
  OSD, lock, or pickers):
  - left: Hyprland workspaces 1..N (filled from Quickshell's Hyprland
    service; active = accent, occupied = bold text, empty = muted)
  - center: `HH:MM` clock, anchored to the centre of the bar itself
    (layout-centered, not ghost-mirrored)
  - right: text placeholders `WiFi BT VOL BAT PWR` (no real data yet)
  - each cluster is its own `Component` behind a `Loader`
- `share/quickshell/theme.qml` (+ `qmldir` singleton `Theme`) —
  token stub for Phase 1a; the real token engine is Phase 7.
  Nothing reads `~/.config/meridian/tokens.json`.
- `bin/mer-shell` — launcher: resolves absolute quickshell path,
  derives `WAYLAND_DISPLAY` / `XDG_RUNTIME_DIR` /
  `DBUS_SESSION_BUS_ADDRESS` (fallback `unix:path=$XDG_RUNTIME_DIR/bus`)
  from the live session, waits (bounded) for the Wayland socket,
  takes flock on `$XDG_RUNTIME_DIR/mer-shell-instance.lock`, refuses
  a second quickshell, then execs `quickshell -n -p shell.qml`.
  Supports `start` (default), `stop`, `status`, `--dry-run`.
- `lib/mer-supervisor` — minimal opt-in: with
  `MER_SUPERVISOR_LAUNCH_SHELL=1` the respawn child is
  `bin/mer-shell` instead of the placeholder `sleep` (backoff
  unchanged). Default off; Phase 0 smoke passes unchanged.
- `tests/phase1a.sh` — launch/measure/stop smoke against the live
  session, including a screencopy composited-pixel check
  (13 PASS; see below).

API notes (Quickshell 0.3.2, verified with minimal probes first):
PanelWindow anchors/exclusiveZone/`WlrLayershell` work as expected;
`Hyprland.workspaces`/`focusedWorkspace` populate after a refresh
call post-connect; `StdioCollector` uses `dataChanged`, not
`onStreamCollectedChanged`.

## How to run

```sh
# direct, foreground (dev mode, from the repo — no deploy)
~/meridian/bin/mer-shell

# or under the supervisor's respawn/backoff
MER_SUPERVISOR_LAUNCH_SHELL=1 ~/meridian/lib/mer-supervisor start
```

## How to stop

```sh
~/meridian/bin/mer-shell stop          # direct mode
~/meridian/lib/mer-supervisor stop     # supervisor mode (kills shell too)
# emergency: kill the quickshell pid shown by `pgrep -a -x quickshell`
```

## Visibility fix (Dec 20 follow-up)

The layer was mapped (`hyprctl layers`: `meridian-bar 0 0 1366 28`)
but the user saw nothing. Diagnosis, with composited-output
screencopy captures (Quickshell `ScreencopyView`, since `grim` is
unavailable):

- Theme colors are all opaque hex (`#282a36`, `#f8f8f2`, `#bd93f9`,
  `#6272a4`) — not transparent/undefined. Anchors, layer,
  exclusive zone, and size were already correct.
- The real Bar's content was verified correct: root 1366×28
  `#282a36`, workspaces 146×28, clock 39×17, right cluster 173×17,
  offscreen grab 91.9% surface color with text pixels.
- A minimal probe proved `PanelWindow{color:"transparent"}` + an
  opaque child Rectangle *can* paint in the composited output on
  this build, so the transparent window color was not a
  deterministic break — but it remains the one fragile element
  (alpha-format surface) in an otherwise solid opaque strip.

Fix (minimal, `shell.qml` only): `color: "transparent"` →
`color: Theme.surfaceColor`, plus explicit `visible: true`. The
Bar's root Rectangle already uses the same color, so appearance is
unchanged; the window surface is now opaque by construction.
After the fix, composited captures show rows 0–5 at 100%/98%
`#282a36` with the accent row beneath, and `tests/phase1a.sh`
includes this pixel check (82.6% of top rows near `#282a36`).
Whether the user now sees it on their screen is for the human to
confirm visually.

## Measured RAM vs baseline (1784 MB used, +45 MB waiver)

Which delta does the waiver mean? The stated baseline (1784 MB)
is a **system-wide `free -m` used** figure, so the waiver is
coherently read as a **system used delta** (after − before, or
after − 1784). PSS is a stricter, process-attributable measure
that I added; it is not what a system-used baseline can be
compared against directly. Both are reported; neither holds:

| method | measured | vs +45 MB waiver |
| --- | --- | --- |
| system `free -m` used delta (in-run) | +57…+81 MB (noisy; cache-sensitive) | **EXCEEDS by ~12–36 MB** |
| quickshell PSS (`/proc/<pid>/smaps_rollup`) | 108–118 MB | **EXCEEDS by ~63–73 MB** |
| quickshell RSS (`ps -o rss=`) | 186–191 MB | **EXCEEDS by ~141–146 MB** |

Note the stated 1784 MB baseline is itself stale: on Dec 20 the
same box idled at 1654 MB used (after cache eviction), so
"after − 1784" can even be negative while the in-run delta is
positive. The in-run system delta and PSS are the meaningful
figures, and both exceed +45 MB. This needs a human decision
(accept, renegotiate the waiver, or investigate Qt/Quickshell
private memory) — it is not hidden by the smoke test, which
prints the verdict explicitly.

## Rollback

```sh
~/meridian/bin/mer-shell stop || true
~/meridian/lib/mer-supervisor stop || true
# remove Phase 1a additions and restore Phase 0 files
git -C ~/meridian checkout -- lib/mer-supervisor share/quickshell/README.md
rm -rf ~/meridian/share/quickshell/shell.qml \
       ~/meridian/share/quickshell/bar \
       ~/meridian/share/quickshell/theme.qml \
       ~/meridian/share/quickshell/qmldir \
       ~/meridian/bin/mer-shell \
       ~/meridian/tests/phase1a.sh \
       ~/meridian/docs/phase1a.md
```

No live deploy exists to undo: `~/.config/meridian` was never
created and `~/.config/hypr` was never edited.

## UNVERIFIED / degraded

- **UNVERIFIED:** `docs/vision.md` is an empty file in this repo, so
  Phase 1a scope was implemented from the task specification, not
  from vision §11 text. The waiver measurement method in vision.md
  could not be checked.
- **UNVERIFIED:** human visual confirmation. Composited pixels
  are now verified by screencopy capture (top strip = bar surface
  color) since `grim` is unavailable, but the agent has not
  eyeballed the physical screen.
- **UNVERIFIED:** narrow-width layout. Single 1366px monitor here;
  clock centering is structural (`anchors.centerIn` on the bar).
- **UNVERIFIED:** why the user's earlier check saw nothing.
  Current and minimal-probe surfaces paint in composited captures
  at 1.5s and 9s+ ages, before and after the opaque-color fix;
  the earlier report may have been the first-launch binding-loop
  build, a check after the smoke test had already stopped the
  bar, or an intermittent first-commit blank that did not
  reproduce. The opaque window color removes the transparent-
  surface class regardless.
- **Degraded:** no JetBrainsMono Nerd Font installed — clock font
  falls back via family list to Adwaita Mono/monospace; right-side
  placeholders are text, not icons, for the same reason.
- **Degraded:** no `grim`, no `smem` on this box (screencopy via
  Quickshell used instead; PSS read from
  `/proc/<pid>/smaps_rollup`). `qmllint` exists at
  `/usr/lib/qt6/bin/qmllint` (not on PATH) and exits 0 with
  warnings only.
- Quickshell 0.3.2 prints a warning that it was built against
  Qt 6.12.0 while the system Qt is 6.12.1. No crash was observed in
  the probe, direct, or supervisor-mode runs, but this is noted.
- Hyprland workspace *click-to-switch* is not implemented in 1a
  (display only), per scope.
