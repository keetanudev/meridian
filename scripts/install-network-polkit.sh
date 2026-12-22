#!/usr/bin/env bash
# Install the Meridian NetworkManager polkit rule.
# Requires root; the human runs this with sudo.
set -u

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    printf 'install-network-polkit: must run as root (try sudo)\n' >&2
    exit 1
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
SRC="$REPO_ROOT/etc/polkit-1/rules.d/50-meridian-network.rules"
DST="/etc/polkit-1/rules.d/50-meridian-network.rules"

if [[ ! -f "$SRC" ]]; then
    printf 'install-network-polkit: source rule not found: %s\n' "$SRC" >&2
    exit 1
fi

mkdir -p /etc/polkit-1/rules.d
install -m 0644 "$SRC" "$DST" || {
    printf 'install-network-polkit: install failed\n' >&2
    exit 1
}

printf 'Installed %s\n' "$DST"

# Check the invoking user is in the network group (warning only).
if id -nG | tr ' ' '\n' | grep -qx network; then
    printf 'network group: OK (user is in network group)\n'
else
    printf 'network group: WARN (user is not in network group)\n'
fi

# Verify nmcli reports settings.modify.system = yes.
perm=$(nmcli general permissions 2>/dev/null | awk '$1=="org.freedesktop.NetworkManager.settings.modify.system" {print $2}')
if [[ "$perm" == "yes" ]]; then
    printf 'nmcli settings.modify.system: OK (yes)\n'
else
    printf 'nmcli settings.modify.system: WARN (got %s, expected yes)\n' "${perm:-missing}"
fi

printf 'Next step: reload the shell or log out/in if NetworkManager was already running.\n'
