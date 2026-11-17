---
name: tsv-build-test
description: Build, flash and automatically test a LineageOS 24 build on the Lenovo ThinkSmart View (CD-18781Y) in one run (build host → update image set → EDL via lk2nd → flash with readback verify → boot → hardware, health, button and performance checks → PASS/WARN/FAIL verdict against limits and the previous run). Use after every device-tree change, when the user asks to build/flash/test a build, or asks whether a build is "good" or got slower.
---
# ThinkSmart View: build + flash + automatic test

Everything runs from this repo with `tools/build-test.sh`. You run the commands; the user is only needed when a build does not boot, and for the checks listed under "Still manual".

## 0. Before the first run (check, don't assume)
- `tools/local.env` exists (copy `tools/local.env.example`): `ANDROID_SERIAL` (the ThinkSmart; other Android devices may be on USB), `TSV_HOST`/`TSV_KEY`/`TSV_RROOT` for the build host (see `docs/building.md`), optionally `TSV_LOADER`/`TSV_EDL`.
- The device runs a userdebug build with **Rooted debugging** on: `adb root` works.
- A **full EDL backup** of this unit exists (`docs/flashing.md` step 2). Never flash without one.
- The source tree on the build host has the device-tree commit you want to test (rsync or git pull there first).

## 1. Run
```bash
tools/build-test.sh <tag>                          # build + images + flash + test (keeps user data)
tools/build-test.sh <tag> --skip-build             # image set flash-images-<tag> already built
tools/build-test.sh <tag> --skip-build --skip-flash   # only test what runs on the device now
```
Use a new tag per build (`build12`, ...): `make-flash-images.sh` refuses to overwrite a set. A full run takes ~15 min plus build time. Run it in the background and wait for it to finish; do not interrupt it, above all not during `fastboot` or `edl` steps.

The pipeline **only flashes update sets** (boot/system/vendor). It refuses clean sets, because those erase user data. A clean install stays a manual, confirmed step (`tools/flash-clean.sh`).

## 2. Read the verdict
The report folder is printed at the end (`tests/reports/<date>-<tag>/`):
- `verdict.md`: every metric with its value, the previous run, the limits from `tests/thresholds.conf`, and PASS/WARN/FAIL. Exit code 1 = FAIL.
- `health.txt`: details behind the health numbers (denials, crashes, kernel warnings, services).
- `report.md`: the hardware test (`hwtest.sh`); `raw/`: full logcat, dmesg, jank and launch output.

How to handle the verdict:
- **FAIL**: do not keep building on top of it. Find the cause in `health.txt` / `raw/`, fix it, and run a new build.
- **WARN "regression vs previous"** on a performance number: run `--skip-build --skip-flash` once more. Launcher jank alone varies about ±3 points between runs. Only a repeatable regression counts.
- **New SELinux denial or service crash**: look at the full line in `raw/logcat-all.txt` / `raw/dmesg-health.txt` (the `comm=` field shows who). Add it to `tests/health-known.txt` **only** once you have shown it is harmless, and say why in the commit. Never use that file to make a build pass.
- `boot_s` missing: the events log rolled over. Only a fresh boot measures it.

## 3. When something goes wrong
| Stopped at | Do |
|---|---|
| `lk2nd fastboot did not appear` | The user power-cycles the device and chooses **EDL** in the lk2nd menu (volume keys + power/slider). Then rerun with `--skip-build`. |
| `no EDL after reboot-edl` | Check `lsusb` for `05c6:9008`. Try another USB 2.0 port or cable. |
| `verify failed` | The device stays in EDL. **Do not reboot.** Flash again with `tools/flash-clean.sh flash/flash-images-<tag>`, or the previous good set. |
| `no boot_completed after 6 min` | The build does not boot. The user picks EDL in the lk2nd menu, then you flash the **previous** good set with `tools/flash-clean.sh` and `edl reset`. |

Never write `aboot`, `persist`, `modem`, `sbl1`, `tz` or the GPT. Never `fastboot oem unlock`.

## 4. What is checked
| Script | Checks |
|---|---|
| `hwtest.sh` | 21 hardware checks (`hwtest_fail`) |
| `health-scan.sh` | new SELinux denials, tombstones, app crashes, ANRs, kernel WARN/BUG/Oops, panic records left in pstore, crashing or restarting init services, `tsv-buttons` running |
| `button-test.sh` | injects mute-switch and slider events into `gpio-keys` (root), checks that the screen toggles and that opening the slider does not launch a camera app; puts the switch state back |
| `metrics.sh` | boot time, idle CPU % and interrupts/s, MemAvailable, system_server PSS, jank + p50/p90 (Settings, launcher), cold start of Settings and Glimpse |
| `compare.py` | judges `metrics.env` against `tests/thresholds.conf` and the previous run (>20% worse beyond the noise floor = WARN) |

To change a limit, edit `tests/thresholds.conf` and give the reason in the commit.

## 5. Still manual (ask the user, one thing at a time)
- How the screen looks: rendering glitches in Settings, the launcher, the browser and the app drawer (GMEM/Mesa changes).
- Speaker sound, the camera picture, real button presses, tap-to-wake (`tools/hwstep.sh`).
- Long runs: Wi-Fi stability, heat, many reboots.

## 6. Privacy
`tests/reports/`, `flash/` and `tools/local.env` are gitignored. Keep it that way. Reports contain the unit's MAC address, IP and serial, and can contain camera screenshots. Never commit or paste them in full; quote only the lines you need.

## 7. Afterwards
Give the user a short summary: verdict, what changed compared with the previous run, and anything new in `health.txt`. Note the run in the project log if there is one.
