# Phase 4.5 — Visual identity + motion language

Styling-only pass. No IPC names, state machines, PAM logic, lock
ordering, focus guard, lazy/eager Loader split or failure isolation
changed. No `BackgroundEffect`/`blurRegion` added anywhere (M3).

## 1. Probe summary (before)

- Font: no Nerd Font was installed at first; after the human installed
  `ttf-jetbrains-mono-nerd`, `fc-list | grep -i "JetBrainsMono Nerd"`
  returns JetBrainsMono Nerd Font / NFM / NFP.
- `theme.qml` was the Phase 1a stub: `barHeight 24`, `radius 6`,
  `surfaceColor #282a36`, `textColor #f8f8f2`, `accentColor #bd93f9`,
  `mutedColor #6272a4`, `fontSize 12`.
- `Theme.` references: accentColor 15, barHeight 9, fontSize 52,
  mutedColor 40, radius 12, surfaceColor 12, textColor 21.
- Hardcoded colour literals in QML: only the five in `theme.qml`.
- Bar right cluster: text labels `WiFi/SSID`, `BT`, `BAT%`, `VOL`, `PWR`;
  workspaces were a translucent accent rectangle per active item.
- Panels: flat `#282a36` card, radius 6, muted 1px border, 10px padding,
  320px wide.
- GTK: `text-scaling-factor 1.0`, `gtk-theme Adwaita`,
  `color-scheme default`, `font-name "Adwaita Sans 11"`.
- kitty `font_size 8.0`; fuzzel `size=11`; mako `9`.
- `~/.config/gtk-3.0/` existed but was empty.
- Installed themes: only `Default` and `Emacs` (no dark theme package);
  Adwaita comes from GTK itself.

## 2. Design tokens (`share/quickshell/theme.qml`)

Legacy names (`surfaceColor`, `textColor`, `accentColor`, `mutedColor`,
`barHeight`, `fontSize`, `radius`) remain as aliases.

### Colour

| token | value | use |
| --- | --- | --- |
| bg | `#16161e` | app/screen backdrop |
| surface | `#1a1b26` | panels/bar/cards |
| surfaceAlt | `#24283b` | inputs, tracks |
| surfaceElevated | `#2a2f45` | hover/select |
| border | `#14ffffff` | 8% white hairline |
| borderStrong | `#29ffffff` | 16% white |
| text | `#c0caf5` | primary text |
| textDim | `#a9b1d6` | secondary text |
| muted | `#565f89` | captions/empty |
| accent | `#7aa2f7` | accent |
| accentDim | `#7aa2f733` | accent @20% |
| accentText | `#16161e` | on accent |
| error | `#f7768e` | errors |
| success | `#9ece6a` | success/charging |
| warning | `#e0af68` | warning |
| shadow | `#00000066` | elevation tint |

### Space / radius / type

- Spacing: `space1..space6` = 4 / 8 / 12 / 16 / 20 / 24.
- Radius: panel 10, row/input 8, pill/switch 999, chip 6.
- Type: base 12, small 11, emphasis/clock 13, lock clock 72;
  icons 16 (bar) / 18 (panel header).
- Font stack: `JetBrainsMono Nerd Font, Adwaita Mono, monospace`.

## 3. Motion language

| token | value | curve |
| --- | --- | --- |
| motionFast | 120 ms | enter/exit |
| motionBase | 200 ms | enter |
| motionSlow | 280 ms | enter/move |
| motionOverlay | 220 ms | move |
| motionSpring | 320 ms | spring |

Bezier curves (QML `Easing.Bezier` control points):

- enter `[0.22, 1, 0.36, 1]` — fade/scale in.
- exit `[0.64, 0, 0.78, 0]` — fade/scale out.
- move `[0.16, 1.0, 0.30, 1]` — position/size/slide.
- spring `[0.34, 1.56, 0.64, 1]` — small confirmations only.

Choreography implemented:

- Panel open: opacity 0→1 + scale 0.96→1 from the top edge.
- Toast enter: x +24→0, opacity 0→1, scale 0.98→1; stack reflow animates y.
  Critical: error border with one 160 ms pulse.
- OSD: 160 ms OutExpo fill chase (M13 exception), 120 ms show fade,
  160 ms hide fade then unmap.
- Bar: hover scale 1.03, press 0.97, accent tint on hover.
- Workspace: shared accent pill slides with the 120 ms `motionFast` move
  curve.
- Input focus ring: border animates to accent / back.
- Lock: clock fade + 1.04→1, date at +120 ms, field at +200 ms;
  wrong password shakes ±6 px for ~160 ms and flashes the field border.
- Switch: thumb slides on `motionFast`.
- `MER_REDUCE_MOTION=1`: every duration becomes 0 and every curve becomes
  linear; no scale overshoot.

## 4. Components (`share/quickshell/components/`)

Declared as module types in `share/quickshell/qmldir` so nested test
harnesses can resolve them through `import ".."`:

- `Icon.qml` — Nerd Font glyph with size/tint.
- `SectionTitle.qml` — uppercase, letter-spaced, muted heading.
- `Divider.qml` — 1px hairline with 8px vertical margin.
- `PanelRow.qml` — 36px row shell with hover elevation.
- `PillButton.qml` — 28px pill button, primary/secondary.
- `Switch.qml` — 36×20 switch with sliding thumb.
- `TextInputField.qml` — input shell with animated focus ring.
- `PanelCard.qml` — shared panel chrome (surface, border, radius,
  padding, header, `esc` hint, scroll cap, open animation).

Refactored to use them: `WifiPanel`, `BtPanel`, `PowerPanel`, `Toasts`,
`LockUi`, `OsdSurface` (OSD keeps its minimal track-only look),
`SliderRow`.

## 5. Bar

- Nerd Font icons replace labels: Wi-Fi `󰖩/󰤭`, Bluetooth `󰂯/󰂲`,
  volume `󰕾`, battery `󰁹`, power `󰐥`.
- Refinement after the first visual pass: no on-hover label surface and
  no bar-height growth (it made the whole bar appear to move). Hover is
  now a quiet 20px `surfaceElevated` pill + accent tint only; labels
  live in `Accessible.name/description` for screen readers.
- Bluetooth shows the on glyph whenever the adapter is powered
  (`Bt.powered`), not only when a device is connected; Wi-Fi shows the
  on glyph whenever the radio is enabled.
- Icon size 14 in the bar, module padding 6 wide, cluster gap 4,
  workspace width 24 / gap 6.
- Workspaces: active = solid accent pill with `accentText` bold label,
  occupied = text, empty = muted; the pill slides between workspaces on
  the 120 ms `motionFast` move curve so it keeps up with rapid switches.
- Only one dropdown is open at a time: bar clicks close the other
  panels before toggling the target (`closeOtherPanels`).
- Clock stays `anchors.centerIn` the bar (M12), 13px Medium, letter-spacing 0.5.
- Bottom 1px `border` hairline.
- State properties `wifiText/btText/batText` are preserved, so module
  tests keep their handles.

## 6. App scaling (before → after)

| item | before | after |
| --- | --- | --- |
| GTK text-scaling-factor | 1.0 | 0.9 |
| GTK color-scheme | `default` | `prefer-dark` |
| GTK theme | Adwaita | Adwaita (no dark theme installed; prefer-dark) |
| GTK font-name | Adwaita Sans 11 | Sans 10 |
| `~/.config/gtk-3.0/settings.ini` | absent | prefer-dark + Adwaita + Sans 10 |
| kitty font_size | 8.0 | 10.0 |
| fuzzel font size | 11 | 12 |
| mako font | 9 | 10 |

No `QT_SCALE_FACTOR` / `GDK_SCALE` was set. All values stay above the
readability floors (GTK ≥ Sans 9 at scaling ≥ 0.85, kitty ≥ 9,
fuzzel ≥ 10, mako ≥ 9).

## 7. Tests

- `bash -n` clean on all tests and launchers.
- `qmllint` exit 0 on every changed QML (warnings allowed, same as before).
- Suites: phase1a 13/13, phase1c 18/18, phase2 13/13, phase3 15/15,
  phase4a 15/15, phase4b 15/15, phase4c 13/13.
- Two test adaptations, both palette-driven, not loosened intent:
  - `phase1c.sh`: harness QML moved from `lock/` to the shell root so the
    `components/` subdirectory sits inside the config folder; the preview
    text-pixel check now counts light pixels by RGB sum instead of
    assuming the old near-white `#f8f8f2`.
  - `phase3.sh`: OSD fill pixels are counted by RGB sum > 450 (the new
    `text` fill is `#c0caf5`, not near-white), and the mute threshold
    still distinguishes the 35% dim fill.
- PSS: idle shell measured 132 MB (`MER_REDUCE_MOTION=1`) and 124–143 MB
  across suites against the ~137–139 MB baseline; no styling-driven
  increase beyond normal run variance. All suites stayed within their
  existing waivers.
- `MER_REDUCE_MOTION=1`: shell starts, bar present, Wi-Fi panel opens and
  closes, no stuck hidden surface.

## 8. UNVERIFIED / pending human visual check

- Every visual and motion impression: bar icon look, hover pill,
  workspace pill slide, panel open feel, one-panel-at-a-time switching,
  toast slide/reflow, OSD chase,
  lock stagger/shake, accent crossfades.
- GTK app appearance under Adwaita + prefer-dark at 0.9 scaling (no dark
  theme package is installed; app-specific rendering is the human's check).
- Panel close animation is limited: the lazy layer surface unmaps
  immediately (M19), so the exit curve is defined but not observable.
  Toast exit is likewise the delegate/surface teardown, not animated.

## 9. Rollback

The repo had uncommitted work before this pass, so **do not blanket
`git checkout`**. A pre-pass snapshot exists at
`/tmp/mer-phase4.5-backup/quickshell-before.tar.gz` (copy it somewhere
durable if needed).

```bash
cd ~/meridian
tar xzf /tmp/mer-phase4.5-backup/quickshell-before.tar.gz -C ~/meridian share/quickshell

# recorded gsettings before-values
gsettings set org.gnome.desktop.interface text-scaling-factor 1.0
gsettings set org.gnome.desktop.interface color-scheme 'default'
gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita'
gsettings set org.gnome.desktop.interface font-name 'Adwaita Sans 11'
rm -f ~/.config/gtk-3.0/settings.ini

# recorded app font before-values
# kitty font_size 8.0 ; fuzzel size=11 ; mako font 9
```

`tests/phase1c.sh` can be restored with `git checkout -- tests/phase1c.sh`;
`tests/phase3.sh` already had uncommitted changes before this pass, so
restore only the two edited hunks (or use the snapshot/diff).

Suggested tag when the human asks: `v0.0.8-phase4.5`.
