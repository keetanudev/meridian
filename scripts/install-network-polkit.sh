#!/usr/bin/env bash
# Install the Meridian NetworkManager polkit rule idempotently.
# Requires root; the human runs this with sudo. Does not restart polkitd
# (D-Bus activated) and makes no other system changes.
set -u

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    printf 'install-network-polkit: must run as root (try: sudo %s)\n' "$0" >&2
    exit 1
fi

invoking_user=${SUDO_USER:-$(id -un)}
if ! id -u "$invoking_user" >/dev/null 2>&1; then
    invoking_user=$(id -un)
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
SRC="$REPO_ROOT/etc/polkit-1/rules.d/50-meridian-network.rules"
DST="/etc/polkit-1/rules.d/50-meridian-network.rules"

if [[ ! -f "$SRC" ]]; then
    printf 'install-network-polkit: source rule not found: %s\n' "$SRC" >&2
    exit 1
fi

mkdir -p /etc/polkit-1/rules.d || {
    printf 'install-network-polkit: failed to create /etc/polkit-1/rules.d\n' >&2
    exit 1
}
install -o root -g root -m 0644 "$SRC" "$DST" || {
    printf 'install-network-polkit: install failed\n' >&2
    exit 1
}

printf 'Installed %s (root:root, mode 644)\n' "$DST"
printf 'polkitd not restarted (D-Bus activated)\n'

# Warn only if the invoking user is not in the network group; never modify groups.
if id -nG "$invoking_user" | tr ' ' '\n' | grep -qx network; then
    printf 'network group: OK (%s is in network group)\n' "$invoking_user"
else
    printf 'network group: WARN (%s is not in network group; add with: usermod -aG network %s, then log out/in)\n' \
        "$invoking_user" "$invoking_user"
fi

# Verify as the invoking user where possible, so root's nmcli permissions
# cannot mask the user's real polkit answer.
perm=""
if [[ "$invoking_user" != "root" ]] && command -v runuser >/dev/null 2>&1; then
    perm=$(runuser -u "$invoking_user" -- nmcli general permissions 2>/dev/null \
        | awk '$1=="org.freedesktop.NetworkManager.settings.modify.system" {print $2}')
else
    perm=$(nmcli general permissions 2>/dev/null \
        | awk '$1=="org.freedesktop.NetworkManager.settings.modify.system" {print $2}')
fi
if [[ "$perm" == "yes" ]]; then
    printf 'nmcli settings.modify.system: OK (yes)\n'
else
    printf 'nmcli settings.modify.system: WARN (got %s, expected yes)\n' "${perm:-missing}"
fi

printf 'Verify manually: nmcli general permissions | grep settings.modify.system\n'
printf 'Next step: reopen the Wi-Fi panel (or reload the shell) and retry; log out/in if permissions still show no.\n'
