# Hardware test kit

Everything over `adb` (root over ADB on: Developer options → Rooted debugging). With multiple Android devices: `export ANDROID_SERIAL=<serial>`.

| Tool | What |
|---|---|
| `tools/hwtest.sh <label> [--interactive]` | Automatic test: RAM, storage, CPU/cpufreq, thermal, display + **backlight** (sets brightness and reads back sysfs), GPU renderer, touch/keys present, Wi-Fi (IP, MAC, ping, RSSI), Bluetooth, sound card, camera, sensors, HW video decoders, RTC, WebView, dmesg/crashes. Report in `tests/reports/<date>-<label>/report.md`. |
| `tools/hwdiff.sh A/report.md B/report.md` | Compares two runs; flags **REGRESSION** where something used to PASS. |
| `tools/hwstep.sh <reportdir> keys N \| touch N \| sleep \| wake-check \| camera` | Interactive steps (buttons/slider, touch range, tap-to-wake, camera). |
| `tools/jank-test.sh <label>` | Reproducible smoothness test (scroll Settings, open/close app drawer), reports janky frames and percentiles from `gfxinfo`. |
| `tools/backup_verify.py <backupdir> [compare-dir]` | Checks an EDL backup (carves partitions out of `full-emmc.bin`, compares with a second read). |

The mic is tested **silently** (recording only, no test tone). Tip: an all-zero recording almost always means the **mic-mute button** is on (no LED; it cuts the mics in hardware).

## Results (LOS 24, build 3)
- Automatic: 21 PASS / 0 FAIL (same set as the LOS 15.1 baseline)
- Mic 1 / Mic 2: working (1 kHz loopback earlier: 78.1 / 69.5 dB SNR)
- Touch 0–799 × 0–1279, mute button and slider as power button, tap-to-wake: OK
- Smoothness: launcher 8% janky frames (p50 15 ms), Settings p50 10 ms (was 52% / 25 ms and 19 ms)
