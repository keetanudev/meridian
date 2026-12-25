# Visual/motion P0 pass (post phase 5)

Styling-only pass following the Meridian Visual/Motion Audit. No IPC
names, state machines, lock/PAM logic, picker preview/commit
semantics, lazy/eager split, or failure isolation changed. No
BackgroundEffect/blurRegion (M3). No new daemons or polling timers.

## Theme tokens + startup apply

- All palette colour tokens are mutable in `theme.qml` (`bg`,
  `surfaceAlt`, `surfaceElevated`, `textDim`, `accentDim`,
  `accentText`, `error`, `success`, `warning` joined the already
  mutable `surface/text/muted/accent/radius`); `border`,
  `borderStrong`, `shadow` stay palette-agnostic constants.
- `applyTokens()` accepts the full set and derives `accentDim`
  from `accent` when not supplied; `resetTokens()` restores all
  TokyoNight defaults. Partial/old-format token sets are safe.
- Effective radius is `Theme.radius` (default 10):
  `radiusPanel = radius`, `radiusRow = radius - 2`,
  `radiusChip = radius - 4` (clamped >= 0). `PanelCard` uses
  `Theme.radius` directly. No dead radius token.
- `shell.qml` loads the committed palette at startup
  (`MERIDIAN_STATE_DIR` or `$XDG_CONFIG_HOME/meridian` /
  `~/.config/meridian`, `theme.state`, FileView blockLoading) and
  calls `Theme.applyTokens()` on completion. Missing/invalid file
  logs a line and leaves defaults; shell start never fails on it.
- Nord muted raised `#4c566a` -> `#93a1b8` (contrast on `#2e3440`:
  1.69:1 -> 4.78:1, computed). Other palettes keep their muted.
- `palettes.json` built-ins carry the full token set per palette.

## theme.state format

Key=value lines, one token per line: `name=` plus `accent`,
`surface`, `text`, `muted`, `radius`, `bg`, `surfaceAlt`,
`surfaceElevated`, `textDim`, `accentText`, `error`, `success`,
`warning`. Old-format files (first five keys) still apply.
`bin/mer theme <name>` writes the full set (TokyoNight defaults
for fields a user palette omits) and also writes `theme-border`
(next to theme.state) as `rrggbbaa` (accent + `ff`), fetched in a
single python3 invocation.

## Panel chrome + exits

- Panels/picker/toasts: `topMargin/margins.top = Theme.space2`.
  The layer-shell top anchor already starts below the bar's 24px
  exclusive zone, so this measures an 8px gap below the bar
  (verified by screenshot pixel scan: panel top y=32 on 768p).
- `PanelCard`: `Theme.radius`, `borderStrong` border, cheap
  offset shadow rect (`Theme.shadow`, y+3, no blur). Closed scale
  0.97.
- Exit choreography: each panel surface has `closing` +
  `requestClose(instant)` + `cancelClose()` + a `Theme.motionFast`
  timer. Animated close runs the card exit (opacity/scale,
  curveExit) and only then unmaps; instant under
  `MER_REDUCE_MOTION=1` or when another panel opens
  (`shell.qml closeOtherPanels` hides instantly, so the
  one-dropdown rule cannot race). Watchers (`Wifi/Bt/Power.qml`)
  route toggle/hide/backdrop/Esc through it and cancel a pending
  close on rapid re-open. Picker `close()`/`cancelAndClose()`
  gain the same path; re-opening the same mode mid-exit cancels.
- Toasts: departing toast animates out (x -> +16, fade,
  `motionBase`/curveExit) before removal; instant under reduced
  motion. Critical pulse is a one-shot 0.6 -> 1 -> 0 using
  `motionFast`, skipped under reduced motion (previously a
  hardcoded 160ms that stuck at opacity 1).

## Bar

- `iconSize` 14 -> 16; workspace cell 20 -> 24 (gap stays 2);
  inactive module tint `muted` -> `textDim`; press-dimp rect gained
  a 120ms `Behavior on opacity` (no scale transform reintroduced).
  Bar height stays 24 (exclusiveZone unchanged).
- Volume and Power modules now emit `volumeClicked` /
  `powerClicked`, wired in `shell.qml` to the existing Power panel
  (which hosts the volume slider). No new panel, no new IPC.

## Window chrome sync (out of repo)

- `bin/mer theme` writes `<state_dir>/theme-border` (`rrggbbaa`).
- `~/.config/hypr/looknfeel.lua`: border colour reads
  `~/.config/meridian/theme-border` first, then the K.OX path
  `~/.config/kox/pickers/theme-border`, then the shipped gray;
  window `rounding` 6 -> 10 to match `Theme.radius`. Backed up
  before editing; `hyprctl reload` clean, `configerrors` empty.
  `~/.config/kox/*` untouched. Live `theme-border` appears on the
  next `mer theme <name>` commit.

## Verification

- Suites: phase5 27/27, phase4c 13/13, phase1a 14/14.
  phase1c 17/18, phase2 11/13, phase3 13/15, phase4a 14/15,
  phase4b 14/15 — the only root failures are pre-existing
  environment issues reproduced identically on the unmodified
  tree (phase1c PSS waiver: 147MB baseline-code vs 118+28MB
  ceiling; phase2 mako-conflict expecting mako to own the
  notification name while mako autostart is disabled in this
  session). All other failures cascade from those two via the
  regression chains. No test files changed: no assertion needed
  palette updates (existing checks are token/RGB-sum based).
- Live pixel check after supervisor respawn: bar surface
  `#2e3440` (Nord), panel top y=32 (8px gap).
- `qmllint` is not installed on this box; QML syntax is proven by
  the live shell launch and the suites' own harnesses.
