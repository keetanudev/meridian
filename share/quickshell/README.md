# share/quickshell — Meridian shell QML

Phase 1a (dev mode, run from this repo — not deployed to
`~/.config/meridian`):

- `shell.qml` — entry point; one layer-shell Bar surface
- `bar/Bar.qml` — workspaces (left), clock (center), placeholders (right)
- `theme.qml` — token stub (real token engine is Phase 7)

No notifications, OSD, lock, or pickers exist yet. Launch with
`~/meridian/bin/mer-shell`, or via the supervisor with
`MER_SUPERVISOR_LAUNCH_SHELL=1`.
