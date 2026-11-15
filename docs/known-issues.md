# Known issues / open items

| # | Issue | Status |
|---|---|---|
| 1 | **CPU governor `performance`** (all cores at 1.8 GHz) gave a hard reset under GPU load, without a crash log. Do not use it. Cause unknown (power/PMIC limit? HW watchdog?). | open |
| 2 | Screen composition goes entirely through the GPU (`CLIENT`): drm_hwcomposer does not use MDP planes. Possibly a large performance gain to be had. | open |
| 3 | In idle, `audioserver` constantly takes ~6% CPU and the accelerometer interrupt ~3% (`quirks=continuous`). | open |
| 4 | No camera app in the build (the camera itself works at the libcamera level). | open |
| 5 | Full system suspend not available (s2idle only). Fine for a wall panel. | upstream |
| 6 | `adb reboot edl` does not work on LOS 24. Use `adb reboot bootloader` + `fastboot oem reboot-edl`. | documented |
| 7 | Interrupting lk2nd fastboot commands can make lk2nd hang (power cycle needed). | documented |
| 8 | After a cold boot on **LOS 15.1**, Wi-Fi sometimes does not reconnect automatically (for comparison; not yet seen on 24). | info |
| 9 | Button actions (mute/slider → power) are fixed for now; configurable per button is planned (properties, later a settings page). | planned |
