# shellcheck shell=bash disable=SC2034
# What install.sh puts on the system, for install.sh and uninstall.sh.

# DKMS packages, as in dkms/<name>-<version>.
DKMS_PACKAGES=("sc200pc/0.9.0" "ipu-bridge-sslc2000/1.0" "ipu7-psys/1.0")

# The Intel camera stack, and the kernel sources the DKMS packages fetched.
CAMERA_DIR=/opt/ipu7-camera
SOURCE_CACHE=/var/cache/galaxybook6-camera

RELAY_CONF=/etc/v4l2-relayd.d/sc200pc.conf
RELAY_LOCAL=/etc/v4l2-relayd.d/sc200pc.local

# Installed file -> its source in this repository.
declare -A FILES=(
    [/etc/udev/rules.d/70-ipu7-psys.rules]=ipu7-hal/70-ipu7-psys.rules
    [/etc/udev/rules.d/71-ipu7-isys.rules]=ipu7-hal/71-ipu7-isys.rules
    [/etc/dracut.conf.d/galaxybook6-camera.conf]=dracut/galaxybook6-camera.conf
    [/etc/modprobe.d/galaxybook6-ipu7.conf]=modprobe.d/galaxybook6-ipu7.conf
    [/etc/wireplumber/wireplumber.conf.d/50-ipu7-hide-v4l2.conf]=wireplumber/50-ipu7-hide-v4l2.conf
    [/etc/wireplumber/wireplumber.conf.d/51-ipu7-isp.conf]=wireplumber/51-ipu7-isp.conf
    [$RELAY_CONF]=relayd/sc200pc.conf
    [$CAMERA_DIR/bin/ipu7-mains-hz]=relayd/ipu7-mains-hz
    [/etc/systemd/system/v4l2-relayd@sc200pc.service.d/ipu7.conf]=relayd/v4l2-relayd@sc200pc.service.d/ipu7.conf
    [/usr/lib/systemd/system-sleep/galaxybook6-camera]=relayd/galaxybook6-camera.sleep
)

# Files earlier versions of the installer put in place.
OLD_FILES=(
    /etc/dracut.conf.d/90-ipu7-camera.conf
    /etc/wireplumber/wireplumber.conf.d/51-libcamera-relay.conf
    /etc/systemd/system/v4l2-relayd@sc200pc.service.d/override.conf
    /etc/modprobe.d/zz-v4l2loopback-sc200pc.conf
    /usr/share/libcamera/ipa/simple/sc200pc.yaml
)

# Whether two config files differ in more than comments and blank lines.
settings_differ() {  # file file
    ! diff -q <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$1") \
        <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$2") > /dev/null
}

# Keep a copy of a relay config that was edited (or is from another version).
# Neither name ends in .conf: v4l2-relayd starts an instance for each of those.
backup_relay_conf() {
    local backup=$RELAY_CONF.bak
    [[ -f $RELAY_CONF ]] || return 0
    settings_differ "$RELAY_CONF" "$HERE/${FILES[$RELAY_CONF]}" || return 0
    [[ ! -e $backup ]] || backup+=.$(date +%Y%m%d%H%M%S)
    cp -p "$RELAY_CONF" "$backup"
    echo "The settings in $RELAY_CONF differ from the default ones;"
    echo "saved it as $backup."
}

# Give the raw ISYS nodes the access the current udev rules call for.
retrigger_isys_nodes() {
    udevadm trigger --action=change --subsystem-match=video4linux \
        --attr-match=name='Intel IPU* ISYS*'
    udevadm settle --timeout=10 || true
}
