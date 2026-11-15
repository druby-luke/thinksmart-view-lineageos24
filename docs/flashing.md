# Installing LineageOS 24 on the ThinkSmart View (Linux)

Tested from Fedora with [bkerler/edl](https://github.com/bkerler/edl). Takes ~30 minutes, of which ~10 is backup.

> **Everything on the device gets erased.** Step 2 (backup) is not optional: without it you'll never get your unit's unique calibration and MAC addresses (`persist`) back.

## 0. What you need
- A Linux PC with `python3`, `adb`, `fastboot`, `git`, `simg2img` (android-tools), `xz`
- A **USB-C data cable** and a **USB 2.0 port** (the USB-C port is under the rubber foot on the bottom)
- **bkerler/edl** in a venv:
  ```bash
  git clone https://github.com/bkerler/edl ~/edl
  python3 -m venv ~/edl-venv && ~/edl-venv/bin/pip install -r ~/edl/requirements.txt
  sudo cp ~/edl/Drivers/51-edl.rules /etc/udev/rules.d/ && sudo udevadm control --reload   # EDL without root
  ```
- The **stock firmware** `CD-18781Y.200628.084` (contains the firehose loader `prog_emmc_firehose_8953_ddr.mbn`, and is your way back):
  ```bash
  mkdir -p ~/ThinkSmartView && cd ~/ThinkSmartView
  wget https://s3.wasabisys.com/filestash-buk/lenovo-thinksmart-view/CD-18781Y.200628.084.zip
  unzip -j CD-18781Y.200628.084.zip "CD-18781Y.200628.084/image/*" -d image
  ```
- The images from the **release** of this repo, unpacked into one folder (e.g. `flash/`):
  ```bash
  cd flash && xz -dk *.img.xz && sha256sum -c SHA256SUMS     # every line must say OK
  ```

Handy shorthand:
```bash
EDL="$HOME/edl-venv/bin/python $HOME/edl/edl.py --loader=$HOME/ThinkSmartView/image/prog_emmc_firehose_8953_ddr.mbn"
```

## 1. Put the device in EDL
Power off (unplug the power) → USB-C to the PC → hold **Vol+ and Vol−** → plug in power → release after ~5 s. The screen stays black.
```bash
lsusb | grep 05c6:9008      # must show: Qualcomm ... (QDL mode)
```
(Already running LOS 15.1 with root ADB? Then `adb reboot edl` also works.)

## 2. Full backup (do NOT skip)
```bash
B=~/tsv-backup-$(date +%F); mkdir -p $B
$EDL printgpt > $B/gpt.txt
$EDL rf $B/full-emmc.bin                        # complete eMMC, 7.3 GB, ~4 min
$EDL rl $B/parts --skip=userdata --genxml       # every partition separately + rawprogram0.xml
(cd $B && sha256sum full-emmc.bin > SHA256SUMS && cd parts && sha256sum * > SHA256SUMS)
```
Check that `parts/persist.bin` is not all zeros, and put the backup **in a second place** (external drive/NAS).
Optional check: `python3 tools/backup_verify.py $B` (cuts all partitions out of the full image and compares).

## 3. Flash
With our script (writes in the right order, reads everything back, and refuses to continue on a mismatch):
```bash
tools/flash-clean.sh flash/          # ends with: VERIFY OK
```
Or by hand (same thing, without verification):
```bash
$EDL w system   system.img
$EDL w vendor   vendor.img
$EDL w userdata userdata-wipe.img
$EDL w cache    cache-wipe.img
$EDL w oem      metadata-wipe.img    # oem = /metadata in LOS 24
$EDL w boot     boot.img             # lk2nd + kernel, ALWAYS last
```
**Never** write `aboot`, `persist`, `modem`, `sbl1`, `tz` or the GPT.

## 4. First boot
```bash
$EDL reset
```
The first boot takes 1–3 minutes. You'll see the LineageOS setup wizard. Then:
- Settings → About tablet → tap **Build number** 7× → Developer options → **Android debugging** and **Rooted debugging** on (for the test kit).
- Optional: run `tools/hwtest.sh <name>` to check that everything works (see [testing.md](testing.md)).

## 5. Updating later (without wiping)
An update release contains only `boot.img`, `system.img`, `vendor.img`. Getting into EDL from LOS 24:
```bash
adb reboot bootloader            # lk2nd fastboot
fastboot oem reboot-edl          # → EDL
tools/flash-clean.sh flash-update/     # writes only system/vendor/boot, keeps your data
$EDL reset
```
(`adb reboot edl` does **not** work on LOS 24. Never interrupt fastboot commands halfway: lk2nd can hang then, and needs a power cycle.)

## 6. Going back to LineageOS 15.1 / stock
- **Quick, everything back as it was:** `$EDL wf ~/tsv-backup-*/full-emmc.bin` (writes your full backup back), then `$EDL reset`.
- **Clean LOS 15.1** via the stock package + [pgale's guide](https://github.com/pgale/lineage_15.1_Installation_TSV): `edl qfil rawprogram_unsparse.xml patch0.xml image` (bare file names!), then `aboot`/`abootbak` ← `emmc_appsboot.mbn` and the LOS recovery, then sideload.
- Persist damaged? `$EDL w persist ~/tsv-backup-*/parts/persist.bin`.

## Troubleshooting
| Symptom | Fix |
|---|---|
| `Sahara` errors / no 9008 | different USB 2.0 port or cable; enter EDL again |
| Stuck in the lk2nd menu | choose "EDL" in the menu (Vol keys + power/slider) and flash again |
| lk2nd fastboot no longer responds | power cycle; do not interrupt fastboot commands |
| Microphone records only silence | the **mic-mute button** (no LED) is on: press it once |
| Wi-Fi does not connect after first boot | connect once manually in Settings |
