# Hardware: Lenovo ThinkSmart View CD-18781Y

Measured on a real unit (LOS 15.1 and LOS 24, November 2026).

| Part | Details | LOS 15.1 driver | LOS 24 (mainline) |
|---|---|---|---|
| SoC | Qualcomm **APQ8053** (Snapdragon 625 without modem), 8× Cortex-A53 up to 1.8 GHz | 3.18 downstream, 32-bit userspace | Linux 7.3 msm8953-mainline, **64-bit** |
| RAM | 2 GB (~1.9 GB usable) | | + zram |
| Storage | 8 GB eMMC (Samsung `8GTF4R`), 51 GPT partitions | | |
| GPU | Adreno **506** | closed Qualcomm/Moto blobs, GLES 3.2 | **Mesa freedreno**, GLES 3.1 |
| Display | 8" 800×1280 (natively portrait), DSI | | panel driver + lk2nd |
| Touch | Himax (HX83100A; some units FT8201) | `himax-touchscreen` | `Himax Touchscreen` |
| Wi-Fi / BT | **QCA9379** over SDIO, BT `naples_uart` | qca_cld | **ath10k_sdio** + hci_qca |
| Audio | TI **TAS5782M** amplifier + 2 digital mics (DMIC1/2) via Q6 ADSP | closed HAL | qdsp6 + tinyhal, TAS5782M driver |
| Video decoding | Venus | OMX.qcom | **c2.v4l2** (H.264, HEVC) |
| Camera | Samsung **S5KC505A** (front) | Snap app | libcamera (no app in build) |
| Sensors | **VCNL4200** proximity/light, **BMA253/255** accelerometer (double-tap) | Qualcomm sensor HAL | IIO + sensors-iio HAL |
| Buttons | Vol+ (gpio-keys), Vol− (PMIC resin), **mic-mute** (hardware cutoff of the mics, latching, no LED), **camera privacy slider** | slider + mute → KEY_POWER | SW_MUTE_DEVICE / SW_CAMERA_LENS_COVER → `tsv-buttons` → KEY_POWER |
| Ports | USB-C (data/EDL) **under the rubber foot**, separate power input | | |

## Boot chain
`PBL (boot ROM, includes EDL) → sbl1 → tz/rpm → aboot (stock LK, locked) → boot partition`

- LOS 15.1 uses a patched `aboot` from the stock package and a 3.18 kernel in `boot`.
- LOS 24 puts **lk2nd** (signed, AVB1) in the first 512 KiB of `boot`; the Android payload (kernel + DTB + ramdisk) follows at 512 KiB. The stock LK boots any AVB1-signed image, so you **do not need to unlock** anything.

## Modes and how to get there
| Mode | How | USB ID |
|---|---|---|
| **EDL** (9008) | Power off → hold **Vol+ and Vol−** → plug in power → release after ~5 s (screen stays black). From LOS 15.1: `adb reboot edl`. From LOS 24: `adb reboot bootloader` and then `fastboot oem reboot-edl`, or choose "EDL" in the lk2nd menu. | `05c6:9008` |
| lk2nd fastboot/menu | `adb reboot bootloader` (LOS 24) | `18d1:d00d` |
| Recovery (15.1) | Hold Vol+ while plugging in power | |

Use a **USB 2.0 port** for EDL; Sahara errors usually mean a bad port/cable.

## Partitions (relevant)
| Partition | Size | Role | Touch it? |
|---|---|---|---|
| `persist` | 32 MiB | **unit-unique**: calibration, MAC addresses | **never**, backup only |
| `modemst1/2`, `fsg`, `fsc`, `devinfo`, `sec`, `DDR` | small | unit-unique | never |
| `sbl1`, `rpm`, `tz`, `aboot`, … (+ `bak`) | | bootloader chain | never (except restoring your own backup) |
| `modem` | 84 MiB | firmware (ADSP, Venus, Wi-Fi/BT) | no, read only |
| `boot` / `recovery` | 32 MiB each | lk2nd + kernel / recovery | yes |
| `system` | 1.5 GiB | Android (EROFS) | yes |
| `vendor` | 384 MiB | vendor + firmware | yes |
| `oem` | 100 MiB | used as `/metadata` in LOS 24 | yes (clean install) |
| `cache` | 126 MiB | | yes |
| `userdata` | ~4 GiB | your data | yes (wipe) |
