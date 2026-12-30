#!/bin/bash
# Install the SC200PC camera stack for the Samsung Galaxy Book6 Ultra and
# Pro.
#
# Run with sudo, after a Machine Owner Key is enrolled (see README).
#
# The camera runs through the IPU7 hardware ISP (Intel camera HAL +
# icamerasrc), relayed into a v4l2loopback device that browsers (through
# PipeWire) and Zoom use. It is built from source during the install and
# needs two files from Samsung's Windows camera driver, which cannot be
# shipped here; see --windows-driver.
#
#   --windows-driver <path>  Samsung's camera driver download (a .zip, as a
#                            path or URL), the Microsoft Update Catalog .cab,
#                            or a directory holding the unpacked files.
#                            Without it, win/ and mounted Windows partitions
#                            are searched, then the driver is downloaded from
#                            Samsung.
set -euo pipefail

HERE=$(dirname "$(readlink -f "$0")")

# shellcheck source=files.sh
. "$HERE/files.sh"

windows_driver=
while [[ $# -gt 0 ]]; do
    case $1 in
        --windows-driver) windows_driver=${2:?--windows-driver needs a path}; shift ;;
        *) echo "Usage: $0 [--windows-driver <zip|cab|dir|url>]" >&2; exit 1 ;;
    esac
    shift
done

if [[ $EUID -ne 0 ]]; then
    echo "Run this with sudo." >&2
    exit 1
fi

# --- Checks --------------------------------------------------------------------

# With Secure Boot on, the kernel only loads modules signed with an enrolled
# key, and DKMS signs with this one. DKMS also creates it by itself, so that it
# exists does not mean it was enrolled.
MOK=/var/lib/shim-signed/mok
if mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then
    if [[ ! -f $MOK/MOK.priv ]]; then
        echo "Secure Boot is on, but there is no MOK signing key, so the kernel" >&2
        echo "would refuse the camera modules. Enroll one first (README, step 1)." >&2
        exit 1
    fi
    # The exit status does not tell enrolled from not enrolled.
    enrolled=$(LC_ALL=C mokutil --test-key "$MOK/MOK.der" 2>&1 || true)
    case $enrolled in
        *'already enrolled'*) ;;
        *'enrollment request'*)
            echo "The MOK signing key waits to be enrolled. Reboot, choose Enroll MOK in" >&2
            echo "MOK Manager (README, step 1), then run this again." >&2
            exit 1 ;;
        *'is not enrolled'*)
            echo "Secure Boot is on, but the MOK signing key is not enrolled, so the" >&2
            echo "kernel would refuse the camera modules. Enroll it (README, step 1):" >&2
            echo "    sudo mokutil --import $MOK/MOK.der" >&2
            echo "    sudo reboot    # then Enroll MOK in MOK Manager" >&2
            exit 1 ;;
        *)
            echo "WARNING: cannot tell whether the MOK signing key is enrolled:" >&2
            echo "    $enrolled" >&2 ;;
    esac
fi

# Another package with the same modules (such as galaxybook6-camera) would
# overwrite these on the next kernel update, or be overwritten.
conflicts=$(grep -lE '^BUILT_MODULE_NAME(\[[0-9]+\])?="?(ipu[-_]bridge|sc200pc)"?' \
    /usr/src/*/dkms.conf 2>/dev/null |
    grep -v -e '^/usr/src/sc200pc-0\.9\.0/' -e '^/usr/src/ipu-bridge-sslc2000-' || true)
if [[ -n $conflicts ]]; then
    echo "Another DKMS package also installs ipu-bridge or sc200pc. Remove it first:" >&2
    while read -r conf; do
        name=$(sed -nE 's/^PACKAGE_NAME="?([^"]*)"?.*/\1/p' "$conf")
        version=$(sed -nE 's/^PACKAGE_VERSION="?([^"]*)"?.*/\1/p' "$conf")
        echo "    sudo dkms remove $name/$version --all; sudo rm -r ${conf%/*}" >&2
    done <<< "$conflicts"
    exit 1
fi

# --- Progress --------------------------------------------------------------------

step=
state="The installed camera, if there was one, has not been changed."
tmp=$(mktemp -d)

finish() {  # exit status
    rm -rf "$tmp"
    if [[ $1 -ne 0 ]]; then
        echo >&2
        echo "install.sh stopped while $step." >&2
        echo "$state" >&2
        echo "It is safe to run it again." >&2
    fi
}
trap 'finish $?' EXIT

# Install files listed in files.sh.
put() {  # installed file...
    local file mode
    for file; do
        mode=644
        [[ ! -x $HERE/${FILES[$file]} ]] || mode=755
        install -Dm "$mode" "$HERE/${FILES[$file]}" "$file"
    done
}

# Whether an initramfs holds modules that dracut/galaxybook6-camera.conf omits.
has_camera_modules() {  # image
    local list
    list=$(lsinitrd "$1" 2>/dev/null) || return 1
    grep -qE '/(intel[-_]ipu[67]([-_](isys|psys))?|ipu[-_]bridge|sc200pc|v4l2loopback)\.ko' <<< "$list"
}

# --- Windows driver files ------------------------------------------------------

step="getting the Windows driver files"
"$HERE/get-windows-files.sh" ${windows_driver:+"$windows_driver"}

# --- Packages ------------------------------------------------------------------

step="installing packages"
kernel=$(uname -r)

mapfile -t packages < <(grep -v -e '^#' -e '^$' "$HERE/packages.txt")
# Ubuntu's generic kernels ship a signed PSYS module; other kernels (e.g.
# XanMod) get one built by DKMS below.
if [[ $kernel == *-generic ]]; then
    packages+=(linux-modules-ipu7-generic)
fi
apt-get install -y "linux-headers-$kernel" "${packages[@]}"

has_ipu7() {  # kernel
    modinfo -k "$1" intel_ipu7 > /dev/null 2>&1
}

step="checking the running kernel"
# The kernel must have the staging IPU7 driver.
if ! has_ipu7 "$kernel"; then
    echo "Kernel $kernel has no intel_ipu7 driver. It is in Linux 6.17 and newer," >&2
    echo "until the kernel drops it from staging in favour of intel_ipu6." >&2
    exit 1
fi

# --- Test builds ---------------------------------------------------------------

# Everything is built before anything installed is replaced, so a failed
# download or build leaves a working camera alone.

# Build as the invoking user, so the checkout and build tree in ipu7-hal/work
# stay theirs; only the result is installed as root.
step="building the Intel camera stack"
builder=${SUDO_USER:-root}
sudo -u "$builder" env VARIANT=system "$HERE/ipu7-hal/build.sh"

# Whether the kernel comes with PSYS itself. DKMS moves such a module out of
# /lib/modules when it installs its own.
ships_psys() {  # kernel
    [[ -n $(find "/lib/modules/$1" "/var/lib/dkms/ipu7-psys/original_module/$1" \
        -name 'intel-ipu7-psys.ko*' -not -path '*/updates/*' 2>/dev/null) ]]
}

# The DKMS packages a kernel needs. ipu-bridge (and PSYS) fetch the sources
# matching the kernel when they are built, so they follow kernel updates.
kernel_packages() {  # kernel
    local pkg
    for pkg in "${DKMS_PACKAGES[@]}"; do
        [[ $pkg == ipu7-psys/* ]] && ships_psys "$1" && continue
        echo "$pkg"
    done
}

# Copy a DKMS package from this checkout, without what an earlier build in place
# left there, which may be for another kernel.
copy_source() {  # package directory
    cp -r "$HERE/dkms/${1/\//-}" "$2"
    rm -rf "$2/hdr" "$2/hdr.tmp" "$2/psys" "$2/ipu-bridge.c"
    find "$2" \( -name '*.o' -o -name '*.ko' -o -name '*.mod*' -o -name '.*.cmd' \) -delete
}

test_build() {  # kernel
    local pkg dir log build=/lib/modules/$1/build make_args=()
    # DKMS passes this itself.
    ! grep -qs '^CONFIG_CC_IS_CLANG=y' "$build/.config" || make_args+=(LLVM=1)
    for pkg in $(kernel_packages "$1"); do
        dir=$tmp/$1/${pkg%/*}
        log=$dir.log
        mkdir -p "$tmp/$1"
        copy_source "$pkg" "$dir"
        if ! make -C "$dir" KVER="$1" KDIR="$build" "${make_args[@]}" > "$log" 2>&1; then
            tail -n 20 "$log" >&2
            echo "Building ${pkg%/*} for kernel $1 failed." >&2
            return 1
        fi
    done
}

# The running kernel has to work. The other installed kernels get the modules
# too, but one they do not build for only gets a warning.
step="test-building the kernel modules for $kernel"
echo "Building the kernel modules for $kernel..."
test_build "$kernel"
kernels=("$kernel")
failed=()
for makefile in /lib/modules/*/build/Makefile; do
    k=${makefile#/lib/modules/}
    k=${k%%/*}
    [[ -e $makefile && $k != "$kernel" ]] && has_ipu7 "$k" || continue
    echo "Building the kernel modules for $k..."
    if test_build "$k"; then kernels+=("$k"); else failed+=("$k"); fi
done

# --- Kernel module settings ------------------------------------------------------

step="installing the kernel module settings"
state="The new camera stack is only partly installed."

# dracut (Ubuntu 26.04, Fedora) would otherwise put these modules in the
# initramfs of every kernel installed from now on, where the IPU firmware is
# missing; see dracut/galaxybook6-camera.conf. This goes before the modules,
# so that they never get into one.
if [[ -d /etc/dracut.conf.d ]] || command -v dracut >/dev/null; then
    put /etc/dracut.conf.d/galaxybook6-camera.conf
fi
put /etc/modprobe.d/galaxybook6-ipu7.conf

# --- Sensor driver, ipu_bridge and PSYS --------------------------------------------

step="installing the kernel modules"

# Earlier versions of this installer keyed ipu-bridge-sslc2000 by kernel.
for old in /usr/src/ipu-bridge-sslc2000-[0-9]*.[0-9]*.[0-9]*; do
    [[ -d $old ]] || continue
    dkms remove "ipu-bridge-sslc2000/${old##*-}" --all 2>/dev/null || true
    rm -rf "$old"
done

dkms_install() {  # package kernel
    local status
    # Only for this kernel: the others may not be able to rebuild it.
    dkms remove "$1" -k "$2" > /dev/null 2>&1 || true
    # Removing it from its last kernel drops the package as well.
    status=$(dkms status "$1" 2>/dev/null || true)
    [[ $status == *"$1"* ]] || dkms add "$1"
    dkms install "$1" -k "$2" --force
}

for pkg in "${DKMS_PACKAGES[@]}"; do
    source_dir=/usr/src/${pkg/\//-}
    needed=
    for k in "${kernels[@]}" "${failed[@]}"; do
        [[ $'\n'$(kernel_packages "$k")$'\n' != *$'\n'"$pkg"$'\n'* ]] || needed=1
    done
    if [[ -z $needed ]]; then
        dkms remove "$pkg" --all > /dev/null 2>&1 || true
        rm -rf "$source_dir"
        continue
    fi
    rm -rf "$source_dir"
    copy_source "$pkg" "$source_dir"
done

for k in "${kernels[@]}"; do
    step="installing the kernel modules for $k"
    wanted=$(kernel_packages "$k")
    for pkg in "${DKMS_PACKAGES[@]}"; do
        if [[ $'\n'$wanted$'\n' != *$'\n'"$pkg"$'\n'* ]]; then
            # The kernel's own module takes over again.
            dkms remove "$pkg" -k "$k" > /dev/null 2>&1 || true
        elif ! dkms_install "$pkg" "$k"; then
            [[ $k != "$kernel" ]] || exit 1
            failed+=("$k")
            break
        fi
    done
done

# --- Boot images ---------------------------------------------------------------------

# An initramfs that dracut built before the settings above may hold the camera
# modules already. Rebuild only those.
step="checking the initramfs images"
bad_images=()
if command -v lsinitrd >/dev/null && command -v update-initramfs >/dev/null; then
    for image in /boot/initrd.img-*; do
        k=${image#/boot/initrd.img-}
        [[ -f $image && -d /lib/modules/$k ]] && has_camera_modules "$image" || continue
        echo "Taking the camera modules out of $image..."
        if ! update-initramfs -u -k "$k" || has_camera_modules "$image"; then
            bad_images+=("$image")
        fi
    done
fi

# --- IPU7 hardware ISP -------------------------------------------------------------

# Swap the new version in by renaming, so a failed copy leaves the old one.
step="installing the Intel camera stack"
rm -rf "$CAMERA_DIR.new" "$CAMERA_DIR.old"
mkdir -p "${CAMERA_DIR%/*}"
cp -a "$HERE/ipu7-hal/work/stage$CAMERA_DIR" "$CAMERA_DIR.new"
chown -R root:root "$CAMERA_DIR.new"
[[ ! -e $CAMERA_DIR ]] || mv "$CAMERA_DIR" "$CAMERA_DIR.old"
mv "$CAMERA_DIR.new" "$CAMERA_DIR"
rm -rf "$CAMERA_DIR.old"
put "$CAMERA_DIR/bin/ipu7-mains-hz"

step="installing the udev rules"
put /etc/udev/rules.d/70-ipu7-psys.rules /etc/udev/rules.d/71-ipu7-isys.rules
udevadm control --reload
udevadm trigger --subsystem-match=intel-ipu7-psys
# Move the raw ISYS nodes off the user's seat now. The ACLs logind already
# granted on them stay until the nodes are recreated, so drop those as well.
retrigger_isys_nodes
if command -v setfacl >/dev/null; then
    for node in /sys/class/video4linux/video*; do
        if [[ -e $node && $(<"$node/name") == "Intel IPU"*" ISYS"* ]]; then
            setfacl -b "/dev/${node##*/}"
        fi
    done
fi

# --- WirePlumber and the relay ------------------------------------------------------

step="setting up the relay"
rm -f "${OLD_FILES[@]}"
put /etc/wireplumber/wireplumber.conf.d/50-ipu7-hide-v4l2.conf \
    /etc/wireplumber/wireplumber.conf.d/51-ipu7-isp.conf
backup_relay_conf
put "$RELAY_CONF" /etc/systemd/system/v4l2-relayd@sc200pc.service.d/ipu7.conf \
    /usr/lib/systemd/system-sleep/galaxybook6-camera
systemctl daemon-reload
systemctl enable v4l2-relayd.service

depmod -a

echo
if [[ -f $RELAY_LOCAL ]]; then
    echo "Your settings in $RELAY_LOCAL override the defaults."
elif compgen -G "$RELAY_CONF.bak*" > /dev/null; then
    echo "To keep settings from $RELAY_CONF.bak*, put them in"
    echo "$RELAY_LOCAL (README, \"Settings\")."
fi
if [[ ${#failed[@]} -gt 0 ]]; then
    echo "WARNING: the kernel modules could not be installed for these kernels, so the" >&2
    echo "camera may not work when you boot them: ${failed[*]}" >&2
fi
if [[ ${#bad_images[@]} -gt 0 ]]; then
    echo "WARNING: these boot images still hold the camera modules, so the camera may not" >&2
    echo "work after booting them (README, \"Kernel updates\"): ${bad_images[*]}" >&2
fi
driver=$(readlink /sys/bus/pci/devices/0000:00:05.0/driver || true)
if [[ ${driver##*/} == intel-ipu6 ]]; then
    echo "NOTE: the ipu6 driver holds the camera's IPU now. After the reboot the ipu7"
    echo "driver should have it (/etc/modprobe.d/galaxybook6-ipu7.conf)."
fi
echo "Installed. Reboot; the camera then appears as \"Virtual Camera\"."
