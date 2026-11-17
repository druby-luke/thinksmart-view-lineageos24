# LineageOS 24 (Android 17) for the Lenovo ThinkSmart View (CD-18781Y)

Unofficial LineageOS **24.0 / Android 17** for the Lenovo ThinkSmart View, on a **mainline Linux 7.3** kernel with **lk2nd**.
Until now LineageOS 15.1 (Android 8.1, kernel 3.18, 32-bit) was the newest stable option for this device.

This repo contains:

| | |
|---|---|
| [`docs/hardware.md`](docs/hardware.md) | Hardware, partitions, boot chain, what works on 15.1 vs. 24 |
| [`docs/flashing.md`](docs/flashing.md) | **Installation tutorial** (Linux, EDL): backup, flashing, verification, rollback to 15.1 |
| [`docs/building.md`](docs/building.md) | Building it yourself (podman, optionally on a separate build PC over SSH) |
| [`docs/testing.md`](docs/testing.md) | Hardware test kit: verify that every part works |
| [`docs/known-issues.md`](docs/known-issues.md) | Known problems and open items |
| [`tools/`](tools) | Flash, test and build scripts |
| **Releases** | Ready-made images (boot / system / vendor / wipe images) + SHA256SUMS |

Device tree, patches and our changes: **[druby-luke/tsv-lineage, branch `tsv-dev`](https://github.com/druby-luke/tsv-lineage/tree/tsv-dev) (fork of salaman/tsv-lineage)**.

## Status

| Working | Not (yet) working / limited |
|---|---|
| Display + backlight, touch, tap-to-wake | Full system suspend (s2idle only) |
| GPU (Mesa freedreno, OpenGL ES 3.1), hardware H.264/HEVC decoding | No camera app included (camera itself is detected) |
| Wi-Fi (ath10k), Bluetooth | Volume keys: not yet tested in our test runs |
| Speaker, **both** microphones (tested: 1 kHz loopback, 78 / 69 dB SNR) | `performance` CPU governor gives a hard reset, do not use it |
| Light/proximity sensor, accelerometer, thermal | |
| **Mic-mute button and camera slider act as power button** (as on 15.1) | |
| SELinux enforcing, root over ADB (userdebug) | |

Measured improvement from GMEM rendering alone: launcher jank **48% → 16%**, Settings frame time median **19 → 12 ms**; together with 0.5× animations: launcher **8%**, Settings **10 ms**.

## What this project adds on top of salaman/tsv-lineage

This project builds on [salaman/tsv-lineage](https://github.com/salaman/tsv-lineage) (the LineageOS 24 port that first got Android 17 booting on this device). Our own work on top of it:

### Improvements to the ROM (in [`tsv-dev`](https://github.com/druby-luke/tsv-lineage/tree/tsv-dev))
| Improvement | Before | After |
|---|---|---|
| **Mic-mute button and camera slider work as power button** (new `tsv-buttons` service + SELinux policy + kernel wakeup patch), like on the old LOS 15.1 | buttons did nothing for the screen; could not wake the device | every press of the mute button / every slider movement turns the screen on or off, also from sleep |
| **Faster graphics**: Mesa GMEM tile rendering on the Adreno 506 instead of the "sysmem" fallback | launcher 48% janky frames, p50 24 ms; Settings p50 19 ms | GMEM alone: launcher **16%**, p50 **17 ms**; Settings p50 **12 ms** (together with 0.5× animations: launcher **8%**, Settings p50 **10 ms**) |
| **Shorter animations (0.5×) and no window blur** as defaults | 1.0× animations, blur on | snappier feel, ~⅓ fewer frames per transition |
| **Build fix** for current LineageOS 24 (timekeep patch already merged upstream) | build broke while applying patches | builds again on the current source |

### Tooling and documentation (this repo)
- **Complete flash tutorial** with mandatory full EDL backup, verification and the way back to 15.1
- **`flash-clean.sh`**: flashes in the right order, **reads every partition back and compares hashes**, stops on any mismatch; supports updates without wiping data
- **Hardware test kit** (`hwtest`, `hwdiff`, `hwstep`): 21 automatic checks + interactive tests, comparison against a LOS 15.1 baseline, regression detection
- **Smoothness test** (`jank-test.sh`) to measure every optimization in numbers
- **Automatic build test** (`build-test.sh`): build → flash (no buttons, readback verified) → hardware, health, button and performance checks → PASS/WARN/FAIL against limits and the previous build; also as a Claude Code skill (`.claude/skills/tsv-build-test`)
- **Backup verification** (`backup_verify.py`): double reading of the full eMMC, carving and comparing partitions
- **Build on a separate PC over SSH** (`remote.sh`) and reproducible image sets (`make-flash-images.sh`)
- **Ready-made, tested images** in the Releases (the upstream repo publishes none)
- Documented findings: EDL route on LOS 24 (`fastboot oem reboot-edl`), mic-mute is a hardware switch without LED, `performance` governor causes a hard reset, client composition as a remaining bottleneck

## ⚠️ Read this first

- **Only for the CD-18781Y with the stock partition layout.** Experimental, unofficial, no warranty.
- Flashing **erases all data**. Always make a **full EDL backup first** (see the tutorial): `persist` contains your unit's unique calibration and Wi-Fi/BT MAC addresses, which you cannot get from anywhere else.
- Never unlock the stock bootloader (`fastboot oem unlock`): the stock LK crashes on it. Not needed either.
- The device is (practically) unbrickable thanks to Qualcomm EDL mode in the boot ROM, as long as you have your backup and the stock firmware.


## Credits
- [LineageOS](https://lineageos.org) and its mainline device family (`device/mainline/*`, `hardware/mainline/*`)
- [salaman/tsv-lineage](https://github.com/salaman/tsv-lineage): the LineageOS 24 port this work builds on
- [msm8953-mainline](https://github.com/msm8953-mainline) (kernel) and [lk2nd](https://github.com/msm8916-mainline/lk2nd)
- [Felix Kaechele](https://gitlab.com/kaechele/postmarketos-vendor-lenovo-cd-18781y) (speaker DSP tuning, postmarketOS port)
- [bkerler/edl](https://github.com/bkerler/edl)
- The [Home Assistant community thread](https://community.home-assistant.io/t/lenovo-thinksmart-view-rom-os-development/676324) and [pgale's LOS 15.1 guide](https://github.com/pgale/lineage_15.1_Installation_TSV)

License of the scripts and documentation in this repo: Apache-2.0. Device tree: see the fork (Apache-2.0 / GPL-2.0 for kernel parts).
