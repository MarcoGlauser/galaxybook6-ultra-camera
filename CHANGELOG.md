# Changelog

## 2026-12-30

By [@z4ziggy](https://github.com/z4ziggy)
([#6](https://github.com/MarcoGlauser/galaxybook6-ultra-camera/pull/6)):

- 1080p NV12 output (was 720p YUY2)
- Much less grain: Samsung's noise reduction and sharpening settings now apply
- Steadier brightness, metered over the whole picture
- Galaxy Book6 Pro support
- Support for other kernels with the staging IPU7 driver, such as XanMod
- The relay restarts a failed camera and stops it for suspend
- Raw IPU7 devices hidden from apps
- `uninstall.sh`, and local settings in `sc200pc.local`
- Fixed a deadlock in the sensor driver

## 2026-12-28

- Fixed flicker stripes under lamps; mains frequency set from the time zone
- Fixed the camera disappearing after kernel updates

## 2026-09-29

- Hardware image processing on the IPU7, replacing libcamera: cleaner picture,
  about a fifth of the CPU time
- One-step installer that also fetches Samsung's Windows driver files
- Automatic slowdown to 24 fps in dim light
- CI builds on Ubuntu 26.04

## 2026-08-11

- First version for the Galaxy Book6 Ultra, based on
  [James Abbott's Book6 Pro driver](https://github.com/Jabbslad/sc200pc-linux),
  with two fixes reported by DC Ippolito
