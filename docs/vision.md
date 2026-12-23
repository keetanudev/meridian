# MERIDIAN: Vision & Architecture Document (v3.1)

Last updated: 2026-12-20. Baseline: Phase 1a complete (bar visible).
Repo: ~/meridian. CLI: `mer`. Tagline: "One shell. Every surface."

## 0. SUMMARY

Meridian is a Wayland-only, monolithic, single-QML-process desktop shell.
Final state: one Quickshell/QML process owns bar, notifications, OSD,
lockscreen, pickers, and panels. The OS layer (CLI, installer, updater,
rollback, token engine, dual-init detection) stays external and disciplined.

It is NOT a Linux distribution, NOT a K.OX fork, NOT systemd-only, NOT X11.

Success criteria:
- Functional: all shell surfaces owned by one process. Wayland-only.
- RAM: <= 1.6 GB idle (aspirational <= 1.5 GB). UNVERIFIED until measured.
- Dual-init: Artix/OpenRC and Arch/systemd from day one.
- Customizability: "opinionated defaults, infinitely customizable underneath."

## 1. POSITIONING & LINEAGE

| Source | Take | Leave |
|---|---|---|
| Omarchy 4.x | curated cohesion, mature install/update UX, single-process architecture | systemd-only, opinionated limits, 1.6 GB+ RAM |
| Ryoku | deep customizability, high visual polish | heaviest RAM, systemd-oriented |
| K.OX prior art | engineering discipline (CLI, atomic deploy, dual-init, rescue bind, rollback) | modular toolkit gluing, lack of UI cohesion |

What Meridian is NOT: not a K.OX edition/fork/shared runtime; not a distro;
not systemd-only; not a plugin marketplace in v0.1; not a Waybar/Mako/GTK
shell in final state; not X11.

## 2. GOALS / NON-GOALS

Goals: monolithic UI (one QML process); modular OS (external `mer` CLI);
dual-init; RAM discipline (<= 1.6 GB idle, ~25 MB per-phase cap with explicit
waivers); resilience (supervisor, rescue bind, lock fallback); Wayland-only.

Non-goals: replacing K.OX; X11/XWayland as primary; plugin marketplace in v0.1;
< 1.0 GB RAM (unrealistic for a full Qt/QML shell with blur).

## 3. REPOSITORY & DISTRIBUTION

Repo layout: bin/ lib/ scripts/ share/quickshell/ etc/ docs/ tests/
The polkit rule `etc/polkit-1/rules.d/50-meridian-network.rules` is required
for non-root NetworkManager profile creation; install it idempotently with
`sudo scripts/install-network-polkit.sh`.

Installer (later phase): atomic staged deploy — stage inside destination,
mv -fTs per file, preserve live-only state, clean staging on failure.
Watched paths never go missing (M1).

Update (later phase): mer update pulls, verifies checksums, stages, renames,
runs mer doctor. Rollback via journal (M7).

State layout (XDG):
- config  ~/.config/meridian/
- state   ~/.local/state/meridian/
- cache   ~/.cache/meridian/
- runtime $XDG_RUNTIME_DIR/meridian/
No overlap with ~/.config/kox or any K.OX path.

## 4. SHELL ARCHITECTURE — ONE QML PROCESS

| Module | Replaces | Surface protocol | Control IPC | State owner | Phase |
|---|---|---|---|---|---|
| Bar | Waybar | LayerShell | shell<->Hyprland (hyprctl eval) | Meridian | 1a (done) |
| Lock | lock.qml | WlSessionLock | shell<->mer CLI (D-Bus) | Meridian | 1c |
| Notifications | Mako | D-Bus org.freedesktop.Notifications | shell<->D-Bus clients | Meridian | 2 |
| OSD | kox-osd | LayerShell | shell<->mer CLI | Meridian | 3 |
| Panels | kox-panel | LayerShell (GTK until Phase 4) | shell<->mer CLI | Meridian | 4 |
| Pickers | coverflow pickers | LayerShell | shell<->mer CLI | Meridian | 5 |

No second owner: Meridian owns org.freedesktop.Notifications when it runs
(Mako disabled then). Meridian owns the bar layer (Waybar removed).

Phased GTK exception (D4): Wi-Fi/BT/Battery panels stay external GTK daemons
until Phase 4.

### 4.1 Component ownership

| Component | Owns | Does NOT own |
|---|---|---|
| supervisor | process lifecycle, respawn, flock ($XDG_RUNTIME_DIR/mer-shell.lock) | surfaces, theme state, user config |
| shell (QML) | all shell surfaces, runtime UI state | OS services, token files (reads only), user config (reads only) |
| mer CLI | command execution, state transitions, rollback journal | runtime UI state, shell lifecycle |
| runtime locks | $XDG_RUNTIME_DIR/mer-shell.lock, $XDG_RUNTIME_DIR/mer-lock.lock | persistent state |
| state journal | ~/.local/state/meridian/journal | runtime UI state |
| token files | ~/.config/meridian/tokens.json | runtime UI state |
| preview files | $XDG_RUNTIME_DIR/meridian/preview.json | committed theme state |

## 5. PROCESS MODEL & CRASH RECOVERY

Supervisor (bin/mer-shell + lib/mer-supervisor):
- respawn backoff 1s,2s,4s,8s,16s cap 30s
- env re-derivation each respawn: HYPRLAND_INSTANCE_SIGNATURE, WAYLAND_DISPLAY,
  XDG_RUNTIME_DIR, DBUS_SESSION_BUS_ADDRESS (fallback unix:path=$XDG_RUNTIME_DIR/bus)
- Wayland socket wait before launch
- flock $XDG_RUNTIME_DIR/mer-shell.lock, no duplicate instances
- log /tmp/mer-shell.log

Rescue bind (M2, M6):
- `mer rescue` is a standalone launcher (kitty -> foot -> alacritty), does NOT
  depend on the QML shell
- lives in an installer-added Hyprland snippet (~/.config/hypr/meridian-rescue.conf)
  OR, in current dev bootstrap, the K.OX rescue bind (SUPER+SHIFT+ESCAPE -> kox-terminal)
- mer doctor checks presence; removed only by mer uninstall

Lock fallback (M3, M4):
- mer lock uses flock $XDG_RUNTIME_DIR/mer-lock.lock
- attempts QML lock; if fail/timeout -> hyprlock fallback
- ordering: locked=false -> Qt.quit() only after PAM success; never exit 0
  unless actually locked; hyprlock fallback on non-zero
- Quickshell 0.3.2 WlSessionLockSurface: do NOT attach BackgroundEffect.blurRegion
  (M3 — aborts lock surface creation). Gate locked=true on Quickshell.screens > 0
  with retry.

Failure isolation (M16): Loader/try-catch per component; one bad widget must not
kill the shell.

## 6. THEME & MOTION TOKENS

Single source of truth: ~/.config/meridian/tokens.json (REQUIRES HUMAN APPROVAL).

Ownership: mer theme writes tokens; QML reads; GTK panels (until Phase 4) read
generated CSS snippet. mer scale owns height/font tokens; mer theme owns accent.

Preview vs commit (M11):
- mer theme preview -> $XDG_RUNTIME_DIR/meridian/preview.json
- mer theme commit -> ~/.config/meridian/tokens.json
- mer theme restore -> reverts preview tier only, never clobbers live state
- mer doctor detects and clears stale previews in $XDG_RUNTIME_DIR

Motion baseline (M13): 250 ms windows/workspaces, 200 ms layers (OutCubic/OutExpo).
Sanctioned exceptions: OSD exponential chase, lock shake, recording pulse.

Phase 1a note: theme.qml is a token stub (no tokens.json read yet). Real token
engine is Phase 7.

## 7. WIDGET / CONFIG SYSTEM v0.1

Manifest (minimal example):
{"zone":"bar.right","options":{"show_battery":{"type":"bool","default":true},
"format":{"type":"string","default":"{capacity}%"}},"layout":{"width":80,"height":24}}

Validation: unknown zone -> reject; unknown option -> reject; type mismatch -> reject.

Sandbox (S5): QML Loader with restricted imports; no eval(), no arbitrary JS;
widgets override only manifest-defined layout/properties; no filesystem access
beyond ~/.config/meridian/widgets/.

Hot-reload: manifest-added widgets load without recompiling the shell.
Out of scope v0.1: full JS plugin API, marketplace.

## 8. CLI & IPC SURFACE (`mer`)

Subcommands: update, doctor, theme, scale, lock, rescue, idle, default,
launcher (Phase 1b), browser (Phase 1b).

IPC (S6): default D-Bus name org.keetanu.Meridian.Shell (REQUIRES HUMAN APPROVAL).
Rejected alternative: Unix socket in $XDG_RUNTIME_DIR/meridian.sock (simpler, no
name ownership/introspection; D-Bus better for multi-client + Qt event loop).

Error handling (M5): distinguish cancelled vs failed; report stderr; no silent
`|| exit 0`.

Hyprland IPC (M6): hyprctl eval or D-Bus; never hyprctl keyword.

Naming: namespace `mer` only; no `kox` commands.

### 8.1 mer doctor checks (OK/WARN/FAIL)

1. init detection: OK if OpenRC or systemd; FAIL if neither
2. Wayland socket: OK if $WAYLAND_DISPLAY in $XDG_RUNTIME_DIR; FAIL if missing
3. D-Bus session bus: probe by connection (busctl --user list / dbus-send /
   [ -S "$XDG_RUNTIME_DIR/bus" ]) — do not rely only on $DBUS_SESSION_BUS_ADDRESS;
   OK if reachable; FAIL if not
4. portal D-Bus name org.freedesktop.portal.Desktop: OK if owned; WARN if missing
5. notification name owner org.freedesktop.Notifications: OK if owned by Meridian;
   WARN if owned by Mako/other; WARN if no owner
6. lock file $XDG_RUNTIME_DIR/mer-shell.lock: OK if present; WARN if missing
7. optional deep-lock probe $XDG_RUNTIME_DIR/mer-lock.lock: OK if acquirable;
   WARN if held
8. supervisor PID/lock consistency: OK if match; FAIL if mismatch
9. rescue bind presence: OK if present; WARN if missing
10. stale preview detection under $XDG_RUNTIME_DIR/meridian/: OK if none;
    WARN if stale (Phase 0: do not delete unless --clear-preview)
11. polkit rule /etc/polkit-1/rules.d/50-meridian-network.rules: OK if present;
    WARN if missing (suggest scripts/install-network-polkit.sh)
12. network group: OK if current user is in network group; WARN otherwise
13. nmcli general permissions settings.modify.system: OK if yes; WARN otherwise

Exit code: 0 if no FAIL, non-zero if any FAIL. WARN does not fail.
Must work with no Hyprland session (live probes WARN/skip; init + CLI checks run).

## 9. DUAL-INIT & SESSION SERVICES

Enablement (later phase): mer install detects init; installs systemd user unit or
OpenRC user script.

Session env (M15): supervisor re-derives XDG_SESSION_TYPE, PATH,
DBUS_SESSION_BUS_ADDRESS on start.

Race protections (M9, M10): supervisor waits for graphical-session.target
(systemd) or equivalent OpenRC state; re-derives HYPRLAND_INSTANCE_SIGNATURE
each respawn.

Health (M8): mer doctor probes D-Bus name org.freedesktop.portal.Desktop,
not command -v.

## 10. RAM BUDGET & MEASUREMENT

Hardware baseline: i3-7100U, 7.6 GB RAM, zram, 1366x768. Re-baseline to Dell
i7 16 GB after Feb.

Targets: <= 1.6 GB idle; <= ~25 MB delta per phase with explicit waivers.

Measurement:
- PSS of the quickshell process is the honest per-shell number:
  PID=$(pgrep -n quickshell); awk '/^Pss:/{print $2}' /proc/$PID/smaps_rollup
- RSS: ps -o rss= -p "$PID"
- free -m ONLY in a clean session (no OpenCode/browser/extra terminals),
  idle 5 min; with OpenCode running free -m is contaminated — do not use it as
  a delta.
- Idle definition: 5 min after login, no browser, no open terminals; note
  whether supervisor counted.
All numbers UNVERIFIED until measured on target hardware.

### Measured Phase 1a (2026-12-20)
- quickshell bar process (pid 5525): PSS ~107–118 MB, RSS ~183–191 MB.
- +45 MB waiver was an estimate and was NOT met; accepted as the real cost of
  the first QML surface on Quickshell 0.3.2 / Qt 6.12.1.
- free -m "used" ~1784–1802 MB during measurement, but OpenCode was running;
  not a valid bare-system baseline. Re-baseline clean before Phase 2.

## 11. MIGRATION PHASES

| Phase | Files | Risk | Rollback | Live/Reboot | RAM delta |
|---|---|---|---|---|---|
| 0: Scaffold | bin/, lib/, tests/ | Low | Delete dir | Live | +~0–10 MB |
| 1a: Bar | share/quickshell/ | Med | Remove bar QML, stop supervisor | Live | measured PSS ~108–118 MB (waiver exceeded; accepted) |
| 1b: Usability | bin/mer (launcher, browser) | Low | Revert bin/mer additions | Live | +0 MB (CLI-only, no new QML) |
| 1c: Lock | share/quickshell/lock | Med | Remove lock QML, revert to hyprlock-only | Live | +28 MB (WAIVER REQUIRED: second surface) |
| 2: Notifications | share/quickshell/notifications | Med | Disable D-Bus name, re-enable Mako | Live | +20 MB |
| 3: OSD | share/quickshell/osd | Low | Disable module | Live | +15 MB |
| 4: Panels QML | share/quickshell/panels | High | Re-enable GTK daemons | Live | UNVERIFIED (expected negative; measure PSS before/after) |
| 5: Pickers | share/quickshell/pickers | Med | Revert to coverflow pickers | Live | +30 MB (WAIVER REQUIRED) |
| 6: Widgets | lib/manifest, loader | Med | Disable custom loader | Live | +10 MB |
| 7: Tokens | lib/tokens, QML bindings | Low | Revert to hardcoded | Live | 0 MB |

Phase 0 DoD: mer --help lists all subcommands; mer doctor runs checks;
supervisor start/stop/backoff/flock verified; no QML surface; rollback=delete dir.

Phase 1a DoD (met): bar visible (hyprctl layers meridian-bar 0 0 1366 28; composited
pixel check), tests/phase1a.sh 13/13, no live deploy, no ~/.config/hypr edits.
Visibility fix: PanelWindow color: Theme.surfaceColor + visible: true (a
transparent PanelWindow did not reliably paint on QS 0.3.2/Qt 6.12.1).

Phase 1b DoD: `mer launcher` and `mer browser` are real (non-stub) subcommands
with --help entries; fuzzel and browser detected and reported; tests/phase1a.sh
still 13/13; no new QML surface; no ~/.config/hypr edits.

## 12. RISKS & MITIGATIONS

| Risk | Mitigation |
|---|---|
| SPOF (QML crash) | supervisor respawn, rescue bind, hyprlock fallback |
| QML/Qt ABI churn | pin Quickshell version (0.3.2), dry-run updates |
| scope creep | strict phase gating, v0.1 widget limits |
| dual-edition maintenance | shared patterns, separate state/repos |
| customization security | sandboxed manifest, no arbitrary JS |
| narrow-width / fractional-scale | QML anchors/implicit sizing; center-anchor rule (layout center, not ghost mirrors); min-width test 800px |

## 13. OPEN QUESTIONS

- OQ1 IPC: D-Bus org.keetanu.Meridian.Shell (REQUIRES APPROVAL)
- OQ2 state paths: XDG as in §3 (REQUIRES APPROVAL)
- OQ3 token format: JSON (REQUIRES APPROVAL)
- OQ4 fallback lock: hyprlock (REQUIRES APPROVAL)
- OQ5 GTK phasing: external until Phase 4 (REQUIRES APPROVAL)
- OQ6 launcher: external Fuzzel in v0.1; in-shell in v0.2 (REQUIRES APPROVAL)

## 14. DECISION LEDGER

| ID | Decision | Rationale | Alternatives |
|---|---|---|---|
| D1 | Name Meridian, CLI mer | brand clarity, short command | mshell, qshell |
| D2 | separate repo/branding | no K.OX dependency | shared runtime |
| D3 | one QML process | cohesion, single owner | multi-process |
| D4 | phased GTK panels | pragmatic RAM/effort | port all now / keep forever |
| D5 | dual-init mandatory | Artix/OpenRC support | systemd only |
| D6 | hardware baseline | i3 now, Dell later | assume high-end |
| D7 | RAM targets | <= 1.6 GB idle, ~25 MB cap | no limit |
| D8 | adapted K.OX patterns | proven | reinvent |
| D9 | supervisor in bash | lightweight | C/Go supervisor |
| D10 | IPC D-Bus | standard, Qt-friendly, name ownership | Unix socket |
| D11 | XDG state paths | isolation from K.OX | ~/.config/kox/meridian |
| D12 | split Phase 1 (1a/1b/1c) | independent rollback | single phase 1 |
| D13 | rescue bind in Hyprland snippet | survives shell crash | bind in shell |
| D14 | preview in $XDG_RUNTIME_DIR | ephemeral | config dir |
| D15 | widget validation strict reject | no silent failures | warn on unknown |
| D16 | Wayland-only | no X11 complexity | support X11 |
| D17 | Phase 1b = usability (launcher+browser), Lock = 1c | user needs daily usability first; Lock deferred | Lock as 1b |

## 15. APPROVAL GATE

Implementation starts only after explicit human approval per phase.

## 16. REVIEW PACKET

Decision ledger: D1–D16 locked; D17 added for the 1b/1c relabel.
Open questions: OQ1–OQ6 with defaults above (all REQUIRES APPROVAL).
Risks: SPOF / Qt ABI churn / RAM bloat / narrow-width as in §12.

Phase list (current):
- Phase 0: Scaffold — done, tagged v0.0.1-phase0
- Phase 1a: Bar — done (PSS ~108–118 MB measured; waiver exceeded, accepted)
- Phase 1b: Usability (launcher + browser) — CLI-only, +0 MB — NEXT
- Phase 1c: Lock — WAIVER REQUIRED +28 MB
- Phase 2: Notifications
- Phase 3: OSD
- Phase 4: Panels QML
- Phase 5: Pickers
- Phase 6: Widgets
- Phase 7: Tokens

Institutional memory (must keep honoring):
M1 atomic deploy; M2 rescue bind contract; M3 QS 0.3.2 blurRegion lock bug;
M4 lock ordering + never exit 0 unless locked; M5 distinguish cancel vs fail;
M6 no hyprctl keyword (use eval); M7 unambiguous live branch/version;
M8 probe D-Bus name not command -v; M9/M10 init race + stale instance signature;
M11 preview vs commit tiers; M12 center-anchor rule; M13 motion baseline +
sanctioned exceptions; M14 no second owner for tokens; M15 session env on cold
TTY boot; M16 widget failure isolation.

Assumptions / UNVERIFIED:
- Whether BackgroundEffect lock crash (M3) is patched in installed Quickshell
  (0.3.2 — assumed not patched; workaround documented in §5).
- Exact D-Bus API surface for custom shell IPC (TBD when Phase 1c lands).
- Phase 4 GTK->QML RAM delta UNVERIFIED (measure PSS before/after).
- Whether free -m baseline is meaningful with any foreground apps running
  (assumed no; use PSS).
