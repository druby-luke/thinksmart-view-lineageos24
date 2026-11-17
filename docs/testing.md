# Hardware test kit

Everything over `adb` (root over ADB on: Developer options → Rooted debugging). With multiple Android devices: `export ANDROID_SERIAL=<serial>`.

| Tool | What |
|---|---|
| `tools/hwtest.sh <label> [--interactive]` | Automatic test: RAM, storage, CPU/cpufreq, thermal, display + **backlight** (sets brightness and reads back sysfs), GPU renderer, touch/keys present, Wi-Fi (IP, MAC, ping, RSSI), Bluetooth, sound card, camera, sensors, HW video decoders, RTC, WebView, dmesg/crashes. Report in `tests/reports/<date>-<label>/report.md`. |
| `tools/hwdiff.sh A/report.md B/report.md` | Compares two runs; flags **REGRESSION** where something used to PASS. |
| `tools/hwstep.sh <reportdir> keys N \| touch N \| sleep \| wake-check \| camera` | Interactive steps (buttons/slider, touch range, tap-to-wake, camera). |
| `tools/launch-test.sh` | Cold start times of Settings and Glimpse (median of 3). |
| `tools/jank-test.sh <label>` | Reproducible smoothness test (scroll Settings, open/close app drawer), reports janky frames and percentiles from `gfxinfo`. |
| `tools/backup_verify.py <backupdir> [compare-dir]` | Checks an EDL backup (carves partitions out of `full-emmc.bin`, compares with a second read). |

The mic is tested **silently** (recording only, no test tone). Tip: an all-zero recording almost always means the **mic-mute button** is on (no LED; it cuts the mics in hardware).

## Automatic build test (one command)

`tools/build-test.sh <tag>` builds on your build host, makes an **update** image set (keeps user data), enters EDL without buttons (`adb reboot bootloader` → `fastboot oem reboot-edl`), flashes with readback verification, waits for the boot and then runs:

| Script | Checks |
|---|---|
| `hwtest.sh` | the 21 hardware checks above |
| `health-scan.sh` | new SELinux denials, native/app crashes, ANRs, kernel WARN/BUG/Oops, panic records in pstore, crashing init services |
| `button-test.sh` | injects mute-switch and slider events (root) and checks the screen toggles and no camera app opens; restores the switch state |
| `metrics.sh` | boot time, idle CPU and interrupts, free memory, jank and frame times, app start times |
| `compare.py` | verdict **PASS / WARN / FAIL** against `tests/thresholds.conf` and against the previous run |

Setup: copy `tools/local.env.example` to `tools/local.env` and fill in your device serial and build host (it is gitignored). Options: `--skip-build` (image set already built), `--skip-flash` (only test the running build). Harmless known findings go in `tests/health-known.txt`, with a reason.
With Claude Code, the skill in `.claude/skills/tsv-build-test` runs this for you and explains the verdict.

Still manual: how the screen looks (rendering glitches), speaker sound, the camera picture, real button presses.

## Results (LOS 24, build 3)
- Automatic: 21 PASS / 0 FAIL (same set as the LOS 15.1 baseline)
- Mic 1 / Mic 2: working (1 kHz loopback earlier: 78.1 / 69.5 dB SNR)
- Touch 0–799 × 0–1279, mute button and slider as power button, tap-to-wake: OK
- Smoothness: launcher 8% janky frames (p50 15 ms), Settings p50 10 ms (was 52% / 25 ms and 19 ms)
