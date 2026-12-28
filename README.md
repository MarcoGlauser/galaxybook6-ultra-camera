# Galaxy Book6 Ultra and Pro webcam driver for Linux

> **This is the maintained fork** of
> [MarcoGlauser/galaxybook6-ultra-camera](https://github.com/MarcoGlauser/galaxybook6-ultra-camera).
> Upstream has had no commits since September 2026. On top of Marco's work,
> this fork adds:
>
> - a fix for a sensor-driver deadlock that could hang the camera until
>   reboot
> - support for any kernel with the staging IPU7 driver (XanMod, newer
>   Ubuntu), not only Ubuntu's 7.0
> - 1920×1080 NV12 output instead of 1280×720 YUY2
> - a relay that restarts the camera by itself after a failure
> - a fix for the camera dying after a kernel update on dracut systems
>   (Ubuntu 26.04, Fedora)
>
> The same changes are offered upstream as pull requests #1–#4. Please report
> problems [here](https://github.com/z4ziggy/galaxybook6-ultra-camera/issues).

Makes the built-in front camera of the **Samsung Galaxy Book6 Ultra** and
**Galaxy Book6 Pro** work on Linux. After installing, the camera shows up as
an ordinary webcam called **Virtual Camera** in browsers and other video apps.

Tested on Ubuntu 26.04 LTS:

- Galaxy Book6 Ultra (model PAMC, `PAMC-960UJH-PTLH-0`), kernel 7.0
  (`7.0.0-34-generic`), tested upstream before this fork's changes
- Galaxy Book6 Pro, XanMod kernels 7.2.15, 7.3.6 and 7.3.7, with this
  fork's changes

Apps tested with this fork's 1080p NV12 output: Google Meet in Firefox (reading
the camera directly, not through PipeWire) and GNOME Snapshot. **Chrome, Zoom,
Teams and Firefox through PipeWire have not been tested with it.** If an app
shows no picture, see [Settings](#settings) for the older YUY2 format, and
please report it.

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
- **Match Windows exactly.** Colours and tone differ from Windows, which also
  adjusts the tone with a neural network. The two pictures have not been
  compared side by side.
- **Windows Hello face login, background blur, or other Windows camera
  effects.**
- **Use its own camera name.** The camera is listed as "Virtual Camera".
  Apps see a stand-in device that carries the picture; the real capture
  devices only deliver raw sensor data.

## Requirements

- Ubuntu 26.04 on a Galaxy Book6 Ultra or Pro, with Ubuntu's kernel or any
  other kernel that has the staging `intel_ipu7` driver (Linux 6.17 or newer,
  see [Kernel updates](#kernel-updates))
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
`mokutil --test-key /var/lib/shim-signed/mok/MOK.der`; the installer checks
the same, and stops if Secure Boot is on and the key is not enrolled.

### 2. Install

```bash
git clone https://github.com/z4ziggy/galaxybook6-ultra-camera
cd galaxybook6-ultra-camera
sudo ./install.sh
sudo reboot
```

The installer adds the packages it needs, builds the sensor driver and the
`ipu_bridge` override through DKMS, builds Intel's camera HAL, `icamerasrc`
and a patched `v4l2-relayd` (as your user, under `ipu7-hal/work/`, a few
minutes; it downloads the sources from GitHub and GitLab), installs the result to
`/opt/ipu7-camera`, and sets up the relay. After the reboot, pick
**Virtual Camera** in the app.

The modules are installed for every kernel on the system that has the IPU7
driver and its headers, not only the running one.

Running it again over an earlier installation of this repository replaces
that installation. Everything is built before anything installed is touched,
so a failed download or build leaves a working camera as it was.

The installer stops if another DKMS package provides the same modules, such as
[galaxybook6-camera](https://github.com/z4ziggy/galaxybook6-camera), and prints
how to remove it.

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

This removes the kernel modules, `/opt/ipu7-camera` and the configuration
files, and brings back the kernel's own `ipu-bridge`. It keeps the Ubuntu
packages and your own relay settings; add `--purge` to remove the settings too.

## Use

Pick **Virtual Camera** as the camera in the app's video settings. In the
browser, allow the site to use the camera when asked.

If the camera is missing, check the service that feeds it:

```bash
systemctl status v4l2-relayd@sc200pc
```

The full log is in `journalctl -b -u v4l2-relayd@sc200pc`. Messages to look for:

- `Input failed: ... Retrying in N s.`: the camera could not start, or
  delivered no frames for 10 seconds. The relay tries again by itself for as
  long as an app is using the camera, waiting 1 to 30 seconds in between.
- `VIDIOC_REQBUFS error: Device or resource busy`: another app holds a raw
  IPU7 node (`sudo fuser -v /dev/video*` names it). Close that app; the next
  retry then succeeds. Installs from before 2026-12-07 let browsers list those
  nodes as "ipu7" cameras.
- `Failed to update tuning 4`: the picture is grainy because the noise
  reduction settings are not found. Installs from before 2026-12-28 have this;
  update and run `sudo ./install.sh` again.

The camera stops when the laptop goes to sleep, because the IPU7 driver refuses
to suspend while it is streaming. After waking up, an app that was using the
camera may need it turned off and on again.

### Settings

`/etc/v4l2-relayd.d/sc200pc.conf` holds the resolution, format, frame rate and
gain range, and is replaced by every install. Put changes in
`/etc/v4l2-relayd.d/sc200pc.local` instead: what is set there wins, and the
installer leaves it alone. (If the settings in `sc200pc.conf` were changed, the
installer saves them as `sc200pc.conf.bak`.)

If lamps cause stripes, the mains frequency is probably set wrong. It follows the
time zone, which cannot be right for all of Japan, for example. Set it to 50 or
60 yourself:

```bash
echo 'IPU7_MAINS_HZ=60' | sudo tee -a /etc/v4l2-relayd.d/sc200pc.local
```

A setting replaces the whole variable. To change `fps-range` or `gain-range`,
copy the complete `VIDEOSRC` line, which must still end in `! videoconvert`.

For an app that does not take NV12, offer YUY2 instead, at some CPU cost:

```bash
echo 'FORMAT=YUY2' | sudo tee -a /etc/v4l2-relayd.d/sc200pc.local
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
  the loopback device, and closes the camera when the last one stops.
  `ipu7-hal/build.sh` builds it from the version Ubuntu packages, with a patch
  that retries a failed camera. The service runs that copy in place of
  `/usr/bin/v4l2-relayd`, which itself stays unchanged. The
  WirePlumber rule `51-ipu7-isp.conf` keeps browsers from also seeing the
  raw sensor as a second camera.
- **Raw capture nodes.** The IPU7 adds about 32 raw `/dev/video*` nodes,
  which Chrome and Firefox (reading V4L2 directly) list as "ipu7" cameras.
  An app that opens one takes the sensor from the relay, and Virtual Camera
  stays dark until that app is restarted. The udev rule
  `ipu7-hal/71-ipu7-isys.rules` puts these nodes on a seat with no session,
  so only root and the `video` group can open them and apps never list them.
- **Graph settings.** The Windows file uses Intel's static-graph format with
  a Windows-only structure version, a two-exposure (DOL) graph, and a packed
  ISYS input layout. `ipu7-hal/` stamps it with the Linux release's hashes,
  rebuilds it as Linux graph 100002, and switches the input feeder to the
  unpacked 16-bit lines the in-tree ISYS delivers. That last mismatch made
  the PSYS firmware accept tasks and silently never complete them.
- **Tuning.** The Windows `.aiqb` files its noise reduction and sharpening
  settings under stream ids 60014 and 60015 and tuning modes 0 to 2. The Linux
  graph asks for stream 60001, so the settings are relabelled and the graph
  set to mode 0; unless both match, the image processor runs on defaults. In
  a well-lit room this cut the grain in a single frame from 3.9 to 0.5 (of
  255) and the change between frames from 6.4 to 2.7. The colour matrices,
  white balance and tone curves (LAIQ `0x108`, `0x104`, `0x10c`) come from
  Intel's Linux OV08X40 tuning, which gives a slightly brighter picture with
  less colour noise than Samsung's own. The AE exposure plan is stretched to 31 ms, the most that
  fits a 30 fps frame, and then 40 ms. `icamerasrc` gets an `fps-range`
  property so AE may stretch the frame down to about 24 fps; gain is
  capped at 27 dB, of which the sensor supplies 15.5x (24 dB).
- **Lamp flicker.** Lamps flicker at twice the mains frequency, and stripes only
  stay away if the exposure is a whole number of flicker periods. Automatic
  detection did not find the frequency here: on 50 Hz mains it chose exposures
  of 24 ms. So the relay sets it with `ipu7-mains-hz`, from the country of the
  system's time zone.

`ipu7-hal/` holds these tools and patches, plus the test scripts used to
develop them (`run.sh`, `control-test.sh`, `noise-measure.py` and others);
run those as root or as a member of the `video` group.
`tools/relay-memory-test.sh` opens and closes the camera repeatedly and shows
whether the relay's memory keeps growing.
`get-windows-files.sh` fetches and checks the Windows files, and
`packages.txt` lists the Ubuntu packages the installer adds.

The GitHub Actions workflow builds all of this on a fresh Ubuntu 26.04 on
every push and weekly: the kernel modules against Ubuntu's current kernel,
the Intel camera stack from Samsung's download, and then checks that the
HAL's own reader accepts every configuration of the converted graph and that
`icamerasrc` loads with the sensor configuration. It cannot test the camera.
The weekly run also builds the modules against the newest mainline kernel or
release candidate, and shows a warning if that fails.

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

- **Group hold.** Every exposure, gain and frame-length update is wrapped in
  `0x3812 = 0x00 … 0x30`, as the Windows driver does. Each update writes all
  three values, and they take effect together. The launch mode `0x3802` is a
  number of extra frames to wait: on raw frames, a change shows up 2 + mode
  frames later. Intel's auto exposure expects 2, so this driver uses `0x00`.
  With a longer delay it never settles and the brightness pulses.
- **Controls before stream-on.** Exposure and gain are programmed while the
  sensor is still in standby, so the first frames do not go out at the init
  table's own values.
- **Automatic frame extension.** When an exposure no longer fits the frame,
  the driver lengthens it, down to 23.7 fps, where 40 ms fits. The Windows
  driver likewise rewrites the frame length with every exposure update.

**Row time and exposure units.** Reading out one row takes 29.5 µs. The frame
length register counts half rows and the exposure registers count quarter rows,
so the init table's 2260 is a frame of 1130 rows. The driver reports whole rows
and the real row time to Intel's software, and converts them when it writes the
registers. (Marco Glauser found the row time from the spacing of lamp flicker
bands. It shows without a lamp too: the sensor delivers no frames when the frame
is shorter than its 1088 rows take at that rate.)

`sc200pc.sys` multiplies the exposure by four in its two-exposure mode, but
writes it unchanged in the normal mode, so by calculation Windows exposes for
about a quarter of the time it asks for. This driver differs from it there on
purpose. On the laptop, a request for 1356 rows (40 ms) gives 23.9 fps. The 72
rows the exposure must stay shorter than the frame were measured with
[another driver](https://github.com/z4ziggy/galaxybook6-camera) for the same
sensor and mode table. The Windows driver keeps launch mode `0x01`.

## Kernel updates

The modules are rebuilt by DKMS for every new kernel, and work on any kernel
that has the in-tree staging `intel_ipu7` driver (Linux 6.17 or newer), not
only Ubuntu's.

- `ipu-bridge-sslc2000` fetches the kernel's own `ipu-bridge.c` for the exact
  kernel version from kernel.org (or, if that fails, from the stable tree's
  mirror on GitHub) and adds the two-line `SSLC2000` entry.
  DKMS installs it to `/updates` so it overrides the in-tree module.
- The hardware ISP needs Intel's PSYS module. Ubuntu's generic kernels ship
  it (`linux-modules-ipu7-generic`); on other kernels, such as XanMod,
  `ipu7-psys` builds it from intel/ipu7-drivers against the staging IPU7
  headers of that kernel, fetched the same way.

Building for a new kernel therefore needs a network connection. The fetched
files are kept in `/var/cache/galaxybook6-camera`, so rebuilding for the same
kernel does not.

**Linux 7.4 and newer.** The kernel is moving IPU7 support from the staging
`intel_ipu7` driver to `intel_ipu6`, and from 7.4 on `intel_ipu6` takes the
device by default. That driver has no PSYS device, which the hardware ISP
needs, so the installer adds `/etc/modprobe.d/galaxybook6-ipu7.conf` to give
the device back to `intel_ipu7`. This has not been tested on a 7.4 kernel yet.
The staging driver is announced to be removed; this camera stack will not work
on a kernel without it until PSYS is available for `intel_ipu6`.

On systems that build the initramfs with dracut (Ubuntu 26.04, Fedora), the
installer adds `/etc/dracut.conf.d/galaxybook6-camera.conf` to keep the
camera modules out of it. Otherwise dracut copies them into the initramfs of
the next kernel, where the IPU7 probes before its firmware is reachable
(`ipu7ptl_fw.bin failed with error -2`) and the camera stays dead until the
driver is rebound. The installer also rebuilds boot images that already hold
these modules. If an older install hit this, rebind it without a reboot:

```bash
echo 0000:00:05.0 | sudo tee /sys/bus/pci/drivers/intel-ipu7/bind
sudo systemctl restart v4l2-relayd@sc200pc
```

Tested on Ubuntu 26.04 with its 7.0 kernel (Galaxy Book6 Ultra), and with
XanMod 7.2.15, 7.3.6 and 7.3.7 (Galaxy Book6 Pro).

## Credits and licence

This repository was created by **Marco Glauser**
([MarcoGlauser/galaxybook6-ultra-camera](https://github.com/MarcoGlauser/galaxybook6-ultra-camera)),
who brought up the hardware ISP path and the Windows graph and tuning
conversion. This fork is maintained by
[z4ziggy](https://github.com/z4ziggy).

The sensor driver was written by **James Abbott**
([Jabbslad/sc200pc-linux](https://github.com/Jabbslad/sc200pc-linux)) for the
Galaxy Book6 Pro. This repository is an Ultra-targeted fork.

The two driver bugs were reported by **DC Ippolito** on Galaxy Book6 Ultra
hardware, in issue 1 of that repository.

`ipu-bridge.c` is from the Linux kernel, by Dan Scally, GPL-2.0. The PSYS
driver in `dkms/ipu7-psys-1.0` is Intel's, from
[intel/ipu7-drivers](https://github.com/intel/ipu7-drivers) (GPL-2.0). Intel's camera
HAL, binaries and `icamerasrc` are fetched from Intel's repositories at build
time under their own licences; the patches in `ipu7-hal/` apply to them.

Licensed GPL-2.0, consistent with the `MODULE_LICENSE("GPL")` the driver
declares. The upstream repository carries no `LICENSE` file; if James Abbott
would prefer different terms, or would rather this not be redistributed, open
an issue and it will be changed or taken down.
