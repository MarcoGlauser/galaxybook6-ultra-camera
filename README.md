# Galaxy Book6 Ultra and Pro webcam driver for Linux

Makes the built-in front camera of the **Samsung Galaxy Book6 Ultra** and
**Galaxy Book6 Pro** work on Linux. After installing, the camera shows up as
an ordinary webcam called **Virtual Camera** in browsers and other video apps.

Tested on Ubuntu 26.04 LTS, on the Galaxy Book6 Ultra (model PAMC,
`PAMC-960UJH-PTLH-0`) with Ubuntu's kernel 7.0, and on the Galaxy Book6 Pro
with XanMod kernels 7.2 and 7.3. Zoom, Google Meet in Chrome and Firefox, and
GNOME Snapshot work; Teams has not been tested.

See the [changelog](CHANGELOG.md) for what is new.

## What it does

- Installs a Linux driver for the camera sensor (an SC200PC), which Linux
  does not support on its own.
- Processes the picture on the laptop's built-in image processor (the Intel
  IPU7), using Intel's camera software and the picture tuning from Samsung's
  Windows driver. This gives automatic exposure, white balance and noise
  reduction, and uses little CPU.
- Delivers 1920×1080 video at 30 fps, slowing to about 24 fps in dim light to
  get a brighter picture.
- Keeps the camera off until an app uses it, and turns it off again when the
  last app stops.

## What is missing

- **Other laptops.** It is only tested on the Galaxy Book6 Ultra and Pro.
  Other laptops with the same camera may need changes.
- **Match Windows exactly.** Colours and tone differ from Windows.
- **Windows Hello face login, background blur, or other Windows camera
  effects.**
- **Use its own camera name.** The camera is listed as "Virtual Camera".
  Apps see a stand-in device that carries the picture; the real capture
  devices only deliver raw sensor data.

## Requirements

- Ubuntu 26.04 on a Galaxy Book6 Ultra or Pro (for kernels other than
  Ubuntu's, see [Kernel updates](#kernel-updates))
- Secure Boot with a Machine Owner Key enrolled (step 1 below), or Secure Boot
  turned off
- An internet connection: the installer downloads Intel's camera software
  and Samsung's Windows camera driver, and builds for a few minutes
- Ubuntu's `universe` repository, which is enabled by default; the installer
  adds every package it needs from there and from `main`

## Install

### 1. Enroll a signing key (Skip if secure boot is disabled)

Secure Boot must be able to trust the modules DKMS builds:

```bash
sudo apt install dkms
sudo dkms generate_mok
sudo mokutil --import /var/lib/shim-signed/mok/MOK.der   # sets a one-time password
sudo reboot
```

At boot, MOK Manager appears: **Enroll MOK → Continue → Yes**, then the
password. Skipping that screen discards the request. Confirm with
`mokutil --test-key /var/lib/shim-signed/mok/MOK.der`.

### 2. Install

```bash
git clone https://github.com/MarcoGlauser/galaxybook6-ultra-camera
cd galaxybook6-ultra-camera
sudo ./install.sh
sudo reboot
```

The installer adds the packages it needs, builds the kernel modules through
DKMS and Intel's camera software as your user under `ipu7-hal/work/` (a few
minutes), installs the result to `/opt/ipu7-camera`, and sets up the relay.
After the reboot, pick **Virtual Camera** in the app.

To update, run `git pull` and the installer again: it replaces the earlier installation, and only once
everything has been built.

### The Windows driver files

The ISP configuration is built from two files of Samsung's Windows camera
driver, `graph_settings_SC200PC_KAFC917_PTL.bin` and
`SC200PC_KAFC917_PTL.aiqb` (`sc200pc.inf`, DriverVer 71.26100.0.11). They
cannot be distributed here, so the installer gets them itself, from the first
of:

1. `win/` in this repository, from an earlier run
2. a mounted Windows partition:
   `Windows/System32/DriverStore/FileRepository/sc200pc.inf_amd64_*`
3. the camera driver on Samsung's
   [download center](https://www.samsung.com/global/galaxybooks-downloadcenter/),
   `BASW-A4296A0R_1063.ZIP` (Intel camera driver 71.26100.23.20550, which
   carries the SC200PC files at 71.26100.0.11), downloaded automatically

To use a copy you already have, pass it with `--windows-driver`: that zip,
the driver's `.cab` from the Microsoft Update Catalog (search for
`SSLC2000`), a directory it was unpacked to, or a download URL.

```bash
sudo ./install.sh --windows-driver ~/Downloads/BASW-A4296A0R_1063.ZIP
```

The files are checked against known checksums and copied to `win/`, which git
ignores. A different driver version is refused, since the conversion has only
been checked against this one.

### Uninstall

```bash
sudo ./uninstall.sh
sudo reboot
```

This keeps the Ubuntu packages and your own relay settings; add `--purge` to
remove the settings too.

## Use

Pick **Virtual Camera** as the camera in the app's video settings. In the
browser, allow the site to use the camera when asked.

If the camera is missing, check the service that feeds it:

```bash
systemctl status v4l2-relayd@sc200pc
```

The full log is in `journalctl -b -u v4l2-relayd@sc200pc`.

- **`Input failed: ... Retrying in N s.`** The camera could not start or
  stopped delivering frames. The relay keeps trying while an app uses it.
- **`Device or resource busy`** Another app holds the camera directly;
  `sudo fuser -v /dev/video*` names it. Close that app.
- **No picture in Firefox, but in other apps.** Firefox through PipeWire can
  fail after another app has changed the virtual camera's frame rate.
- **No picture after sleep.** Turn the camera off and on again in the app.

### Settings

Put your own settings in `/etc/v4l2-relayd.d/sc200pc.local`. They override the
defaults in `sc200pc.conf` next to it, which every install replaces.
Comments need their own line.

```bash
# If lamps cause stripes: 50 or 60 (default: from the time zone)
IPU7_MAINS_HZ=60
# For apps that do not take NV12, at some CPU cost
FORMAT=YUY2
```

Then close the apps using the camera and restart the relay:

```bash
sudo systemctl restart v4l2-relayd@sc200pc
```

## How it works

Out of the box, Ubuntu already loads the IPU7 driver and its firmware, and it
ships Intel's image-processing kernel module (`linux-modules-ipu7-generic`).
Three pieces are missing, and this repository supplies them:

1. **A sensor driver.** No kernel driver claims the ACPI device `SSLC2000`,
   so the sensor sits unused. `dkms/sc200pc-0.9.0` is that driver.
2. **An `ipu_bridge` entry.** Without one, the IPU7 driver never connects to
   the sensor (`no subdev found in graph`). `dkms/ipu-bridge-sslc2000-*` is
   the in-tree `ipu-bridge.c` with the entry added.
3. **An image-processing configuration.** Intel's Linux camera software only
   ships settings for sensors of laptops sold with Linux. `ipu7-hal/` builds
   one from Samsung's Windows files.

The picture flows like this:

```
SC200PC ─CSI─▶ IPU7 ISYS ─▶ Intel camera HAL (PSYS, 3A) ─▶ icamerasrc
                         ─▶ v4l2-relayd ─▶ v4l2loopback "Virtual Camera"
                         ─▶ apps, directly or via PipeWire
```

- **Intel camera HAL** `intel/ipu7-camera-hal` at `e5172cc` (the PTL release
  of 2025-12-10), with the matching `ipu7-camera-bins` and `icamerasrc`,
  built by `ipu7-hal/build.sh`. Their versions are pinned: the converted
  graph settings depend on that release's data layout.
- **v4l2-relayd** runs the HAL only while an application is streaming from
  the loopback device, and closes the camera when the last one stops. It is
  Ubuntu's version with a patch that retries a failed camera.
- **Raw capture nodes.** The IPU7 adds about 32 raw `/dev/video*` nodes, and an
  app that opens one takes the sensor from the relay. The udev rule
  `71-ipu7-isys.rules` and the WirePlumber rules hide them, so only root and
  the `video` group can open them.
- **Graph settings.** The Windows file uses Intel's static-graph format with
  a Windows-only structure version, a two-exposure (DOL) graph, and a packed
  ISYS input layout. `ipu7-hal/` stamps it with the Linux release's hashes,
  rebuilds it as Linux graph 100002, and switches the input feeder to the
  unpacked 16-bit lines the in-tree ISYS delivers. That last mismatch made
  the PSYS firmware accept tasks and silently never complete them.
- **Tuning.** The Windows `.aiqb` files its noise reduction and sharpening
  settings under stream ids and tuning modes the Linux graph does not ask for,
  so they are relabelled; otherwise the image processor runs on defaults and
  the picture is grainy. The colour matrices, white balance and tone curves
  (LAIQ `0x108`, `0x104`, `0x10c`) come from Intel's Linux OV08X40 tuning,
  which gives less colour noise. The AE exposure plan is stretched so AE uses
  the whole frame before raising gain, and `icamerasrc` gets an `fps-range`
  property so AE may stretch the frame down to about 24 fps. Gain is capped at
  27 dB, of which the sensor supplies 24 dB (15.5x).
- **Anti-banding.** Stripes under lamps only stay away if the exposure is a
  whole number of flicker periods, and the HAL's automatic detection does not
  find the mains frequency reliably. The relay sets it from the time zone's
  country instead (`relayd/ipu7-mains-hz`).

`ipu7-hal/` holds these tools and patches, plus the test scripts used to
develop them (`run.sh`, `control-test.sh`, `noise-measure.py` and others).
`get-windows-files.sh` fetches and checks the Windows files, and
`packages.txt` lists the Ubuntu packages the installer adds.

The GitHub Actions workflow builds all of this on a fresh Ubuntu 26.04 on
every push and weekly: the kernel modules against Ubuntu's current kernel,
the Intel camera stack from Samsung's download, and then checks that the
HAL's own reader accepts every configuration of the converted graph and that
`icamerasrc` loads with the sensor configuration. It cannot test the camera.
The weekly run also builds the modules against the newest mainline kernel.

## Sensor driver notes

The sensor driver started as the Galaxy Book6 Pro driver by James Abbott (see
Credits). Two bugs were reported against the Pro driver by DC Ippolito on Ultra hardware
(`Jabbslad/sc200pc-linux` issue 1). Both are fixed here, and both were then
confirmed independently against the OEM Windows driver `sc200pc.sys`
v71.26100.0.11:

**Link frequency: 195 MHz → 416 MHz.** IPU7 ISYS programs its D-PHY timing
from `V4L2_CID_LINK_FREQ`. At the wrong rate the sensor probes, streaming
starts, and no frame ever arrives, with nothing logged. 832 Mbps/lane appears
as a single hardcoded constant in the Windows driver.

**Readout timing and exposure units.** The frame length register counts half
readout rows and the exposure registers count quarter rows: the init table's
2260 is a frame of 1130 rows of 29.5 µs. The driver reports whole rows to V4L2
and converts when it writes the registers. Without that, exposures are shorter
than the HAL asked for, so the picture is noisier and shows stripes under lamps.

**Analogue gain encoding.** The register pair is a 16-bit composite, not a
linear code: `0x3e08` is a thermometer-coded octave (`0x00/0x01/0x03/0x07` =
1/2/4/8×) and `0x3e09` a fine step (`0x10`–`0x1f` = 1.0–1.9375×). The Windows
driver clamps the composite to `[0x10, 0x71f]`, and `0x71f` is exactly
`(0x07 << 8) | 0x1f`, fixing the ceiling at 15.5×. Writing a linear code into
`0x3e09` alone addresses only the fine field, collapsing every request to ~1×.

**Digital gain uses `0x3e07` only.** The OEM driver never writes the coarse
register `0x3e06` — not in its init table, not from any runtime path — so this
driver leaves it at its reset value.

A gain sweep against raw frames confirms the result is linear across the whole
1×–30.5× control range, matching a pedestal of 64 to within ~1.5 LSB at every
step.

Further changes, also matched against the Windows driver:

- **Group hold.** Every update writes exposure, gain and frame length inside
  `0x3812 = 0x00 … 0x30`, so they take effect together. The launch mode
  `0x3802` is a number of extra frames to wait. This driver uses `0x00`, where
  Windows uses `0x01`: Intel's auto exposure expects a change after 2 frames,
  and with a longer delay the brightness pulses.
- **Controls before stream-on.** Exposure and gain are programmed while the
  sensor is still in standby, so the first frames do not go out at the init
  table's own values.
- **Automatic frame extension.** When an exposure no longer fits the frame,
  the driver lengthens it, down to 23.7 fps, where 40 ms fits. The Windows
  driver likewise rewrites the frame length with every exposure update.

## Kernel updates

DKMS rebuilds the modules for every new kernel. Any kernel with the staging
`intel_ipu7` driver (Linux 6.17 or newer) should work, but needs a network
connection to build for anything other than Linux 7.0:

- `ipu-bridge-sslc2000` is the kernel's own `ipu-bridge.c` with a two-line
  `SSLC2000` entry added, installed to `/updates` so it overrides the in-tree
  module. The Linux 7.0 file is included; for others it is downloaded.
- `ipu7-psys` is Intel's PSYS module, for kernels other than Ubuntu's, which
  ship it as `linux-modules-ipu7-generic`.

From Linux 7.4 on, `intel_ipu6` takes over the device but has no PSYS, so the
installer gives it back to `intel_ipu7` (`modprobe.d/galaxybook6-ipu7.conf`).
This is untested, and will stop working once the staging driver is removed.

The installer also keeps the camera modules out of the dracut initramfs. There,
the IPU7 would probe before its firmware is reachable (`ipu7ptl_fw.bin failed
with error -2`), and the camera would be gone after a kernel update. If that
happens, bring it back without a reboot:

```bash
echo 0000:00:05.0 | sudo tee /sys/bus/pci/drivers/intel-ipu7/bind
sudo systemctl restart v4l2-relayd@sc200pc
```

## Credits and licence

The sensor driver was written by **James Abbott**
([Jabbslad/sc200pc-linux](https://github.com/Jabbslad/sc200pc-linux)) for the
Galaxy Book6 Pro. This repository is an Ultra-targeted fork.

The two driver bugs were reported by **DC Ippolito** on Galaxy Book6 Ultra
hardware, in issue 1 of that repository.

**Ziggy** ([z4ziggy](https://github.com/z4ziggy)) added 1080p, the working noise
reduction, Galaxy Book6 Pro and other kernel support, and much of the
reliability work.

`ipu-bridge.c` is from the Linux kernel, by Dan Scally, GPL-2.0. Intel's
[PSYS driver](https://github.com/intel/ipu7-drivers) (GPL-2.0), camera HAL,
binaries and `icamerasrc` are fetched from Intel's repositories at build time
under their own licences; the patches in `ipu7-hal/` and `dkms/ipu7-psys-1.0/`
apply to them.

Licensed GPL-2.0, consistent with the `MODULE_LICENSE("GPL")` the driver
declares. The upstream repository carries no `LICENSE` file; if James Abbott
would prefer different terms, or would rather this not be redistributed, open
an issue and it will be changed or taken down.
