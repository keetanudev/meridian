# Phase 5 — Pickers (theme / wallpaper / cursor / bar)

One lazy picker surface, keyboard-driven, with preview/commit tiers.
PSS waiver: **+30 MB** (measured below). No `BackgroundEffect`/
`blurRegion` anywhere (M3).

## 1. Probe (actual values)

- `~/Pictures/Wallpapers/`: **does not exist**.
- Cursor themes: only `/usr/share/icons/Adwaita/cursors` (63 entries).
- `hyprpaper`: **not installed** (`command -v hyprpaper` empty), so the
  wallpaper mode is "unavailable" on this machine (the code path is
  implemented and mocked in tests).
- `~/.config/meridian/`: did not exist at probe time (created on first
  picker use; `theme/wallpaper/cursor/bar.state` live there).
- IPC handlers: `meridian-lock` (shell.qml) plus per-module
  `meridian-wifi`, `meridian-bt`, `meridian-power`. Phase 5 adds
  `meridian-picker` with `open(mode)`, `close()`, `status()`.
- Lazy pattern: `Loader { active: false; sourceComponent: ... }`, as in
  Phase 4a; the picker Loader activates on the first IPC open.
- `theme.qml`: full token table from 4.5. There was **no accent
  override property**. Chosen approach: the palette tokens
  (`accent`, `surface`, `text`, `muted`, `radius`) are now mutable, with
  `effectiveAccent/effectiveSurface/effectiveText/effectiveMuted`
  aliases and `applyTokens()` / `resetTokens()`. Consumers already
  animate `Theme.accent` etc., so a preview crosses all surfaces.
- Palettes: no existing theme files anywhere → six built-ins in
  `share/quickshell/pickers/palettes.json` (tokyonight, dracula,
  catppuccin, gruvbox, nord, everforest). User themes under
  `~/.config/meridian/themes/*.json` are also accepted by the CLI when a
  flat JSON object/array is supplied.
- Bar styles: only `share/quickshell/bar/` exists (no `bar-styles/`),
  so the bar picker lists a single `default` entry and committing it is a
  documented no-op (no restyle engine in v0.1).
- `mer doctor`: checks 1–13 already existed, including stale-preview
  detection (#10) with `--clear-preview`. Phase 5 adds #14–#18:
  theme/wallpaper/cursor/bar state validity and hyprpaper availability.

## 2. Modes and behaviour

| mode | list source | Enter commits |
| --- | --- | --- |
| theme | built-in palettes (+ user themes in the CLI) | `~/.config/meridian/theme.state` |
| wallpaper | `$MER_WALLPAPER_DIR` or `~/Pictures/Wallpapers` images | `wallpaper.state` + `hyprpaper.conf` + hyprpaper restart |
| cursor | `$MER_ICONS_DIR` or `/usr/share/icons/*/cursors` | `hyprctl setcursor <name> 24` + `cursor.state` |
| bar | existing bar styles (`default` only) | `bar.state` (no-op restyle) |

Picker keyboard: Up/Down move, Enter apply, Esc cancel, click selects
(theme previews on select; a second click on the selected theme commits;
non-theme rows commit on click). The list is a `PanelCard` with
`PanelRow`s, scrolls, and is capped at 60% of the screen height.

Opening the picker closes Wi-Fi/BT/Power; opening any of those closes the
picker (one-dropdown rule, both directions, including module IPC).

## 3. Preview / commit / restore (D14/M11)

- Preview: selecting a theme writes
  `$XDG_RUNTIME_DIR/meridian/preview.json` (`{accent,surface,text,muted,radius}`)
  and assigns the same values to `Theme`, so the 4.5 colour transitions fire.
- Commit: writes the state file through `mer`, deletes `preview.json`, and
  keeps the palette applied.
- Cancel (Esc / click-away / switching mode): deletes `preview.json` and
  re-applies the committed tokens.
- Crash mid-preview: state files are only written on commit, so committed
  state is untouched. A stale `preview.json` is never read at startup; the
  picker uses committed state. `mer doctor` warns about stale previews and
  `mer doctor --clear-preview` removes them.
- `MERIDIAN_STATE_DIR` and `MERIDIAN_RUNTIME_DIR` are honoured as test
  overrides (defaults: `~/.config/meridian` and
  `$XDG_RUNTIME_DIR/meridian`).

## 4. State files

```
theme.state      name=<palette> accent=#rrggbb surface=#rrggbb
                 text=#rrggbb muted=#rrggbb radius=<int>
wallpaper.state  path=/absolute/image
cursor.state     name=<cursor theme>
bar.state        style=<bar style>
hyprpaper.conf   preload = <image>
                 wallpaper = *, <image>
```

Writes are atomic (temp file + `mv`). `preview.json` lives only in the
runtime dir.

## 5. hyprpaper handling

The sketched `monitor = *, path = ..., fit_mode = cover` keys are not
hyprpaper's config syntax, so the meridian-owned file uses the real
syntax (`preload` + `wallpaper`). On commit the CLI kills the pid in
`$XDG_RUNTIME_DIR/meridian/hyprpaper.pid` and starts
`hyprpaper -c ~/.config/meridian/hyprpaper.conf`, recording the new pid.
hyprpaper is not installed here, so this path is **UNVERIFIED live**;
tests drive a mock binary.

## 6. CLI

```
mer theme [name]        mer wallpaper [path]     mer cursor [name]
mer bar [name]          mer pickers
```

With no value each opens the picker over IPC. With a value the CLI writes
the committed state (wallpaper also restarts hyprpaper, cursor calls
hyprctl). Errors are reported on stderr with non-zero status; an empty
argument list prints the picker/usage.

## 7. Tests (`tests/phase5.sh`, 23/23)

- `bash -n`, `qmllint` exit 0.
- Files/IPC/lazy loader/M3 checks.
- CLI: theme commit + unknown palette, bar commit + unknown style, cursor
  via mock hyprctl, wallpaper via mock hyprpaper (old pid killed, new
  started with `-c`), missing hyprpaper fails cleanly with state saved.
- Doctor: theme state OK/WARN, hyprpaper OK/WARN, stale preview WARN,
  `--clear-preview` removal.
- QML harness (mocked dirs, `MER_REDUCE_MOTION=1`): committed palette
  applied and marked, preview changes accent and writes preview.json,
  cancel restores and deletes it, commit writes state and keeps the
  palette applied, reduce-motion durations collapse.
- Live shell: every mode opens one surface, same mode toggles, switching
  keeps one; one-dropdown both ways; one picker path after reload;
  broken `Picker.qml` leaves the bar and lock IPC intact.
- Regressions: `phase4b.sh` 15/15 (includes phase4a 15/15, phase3 15/15,
  phase2 13/13, phase1c 18/18, phase1a 14/14) and `phase4c.sh` 13/13.
- PSS with the picker loaded: **146 MB vs ~139 MB = +7 MB**, inside the
  +30 MB waiver.

## 8. Rollback

```bash
rm -f ~/.config/meridian/{theme,wallpaper,cursor,bar}.state
rm -f ~/.config/meridian/hyprpaper.conf
rm -f "$XDG_RUNTIME_DIR/meridian/preview.json"
cd ~/meridian && git checkout -- share/quickshell bin/mer tests docs
```

(The last line reverts Phase 5 uncommitted work to the Phase 4.5 commit;
commit or stash first if you want to keep any of it.)

## 9. Not done / UNVERIFIED

- Live wallpaper switching and hyprpaper restart timing (hyprpaper absent;
  mock-only) — **UNVERIFIED**.
- Live cursor appearance change (only `hyprctl setcursor` was mocked) —
  **UNVERIFIED** visual.
- Accent crossfade feel across bar/panels/lock, picker open/close feel,
  row stagger, and all visual polish are for the human to check.
- Bar picker is a single-style no-op in v0.1.
- Direct `mer theme <name>` writes the committed state but does not push
  the palette into the running shell; open the picker to apply it live.
  (Documented limitation until the Phase 7 token engine.)
- User theme files are supported only as flat JSON.
