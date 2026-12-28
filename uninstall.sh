#!/bin/bash
# Remove what install.sh installed. Run with sudo.
#
#   --purge   also remove your relay settings (sc200pc.local and the backups
#             of sc200pc.conf in /etc/v4l2-relayd.d)
#
# The Ubuntu packages stay, and so does this checkout with its build tree.
set -euo pipefail

HERE=$(dirname "$(readlink -f "$0")")
# shellcheck source=files.sh
. "$HERE/files.sh"

purge=
case ${1:-} in
    '') ;;
    --purge) purge=1 ;;
    *) echo "Usage: $0 [--purge]" >&2; exit 1 ;;
esac

if [[ $EUID -ne 0 ]]; then
    echo "Run this with sudo." >&2
    exit 1
fi

systemctl stop v4l2-relayd@sc200pc.service 2>/dev/null || true

# DKMS puts the kernel's own ipu-bridge back and runs depmod. The second
# pattern is for versions of ipu-bridge-sslc2000 keyed by kernel, from earlier
# installers.
for pkg in "${DKMS_PACKAGES[@]}"; do
    dkms remove "$pkg" --all 2>/dev/null || true
    rm -rf "/usr/src/${pkg/\//-}"
done
for old in /usr/src/ipu-bridge-sslc2000-[0-9]*.[0-9]*.[0-9]*; do
    [[ -d $old ]] || continue
    dkms remove "ipu-bridge-sslc2000/${old##*-}" --all 2>/dev/null || true
    rm -rf "$old"
done

[[ -n $purge ]] || backup_relay_conf
rm -f "${!FILES[@]}" "${OLD_FILES[@]}"
rmdir --ignore-fail-on-non-empty /etc/systemd/system/v4l2-relayd@sc200pc.service.d 2>/dev/null || true
rm -rf "$CAMERA_DIR" "$CAMERA_DIR.new" "$CAMERA_DIR.old" "$SOURCE_CACHE"
if [[ -n $purge ]]; then
    rm -f "$RELAY_LOCAL" "$RELAY_CONF.bak"*
fi

systemctl daemon-reload
udevadm control --reload
retrigger_isys_nodes

cat <<EOF

Removed. Reboot to unload the camera modules.

The Ubuntu packages install.sh added are still there. If nothing else needs
them, remove the relay and its loopback device with
    sudo apt remove v4l2-relayd v4l2loopback-dkms
or keep them and stop the relay from starting at boot with
    sudo systemctl disable v4l2-relayd.service
The full list is in packages.txt.
EOF
if [[ -z $purge ]] && compgen -G "${RELAY_CONF%.conf}.*" > /dev/null; then
    echo
    echo "Your relay settings were kept: $(compgen -G "${RELAY_CONF%.conf}.*" | tr '\n' ' ')"
fi
