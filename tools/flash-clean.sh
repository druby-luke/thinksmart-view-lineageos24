#!/usr/bin/env bash
# Clean-install an image set from tools/make-flash-images.sh onto the ThinkSmart via EDL, with readback verification.
# Usage: tools/flash-clean.sh flash/flash-images-<tag>        (device must be in EDL, 05c6:9008)
#        If the set has no *-wipe.img (update set), only system/vendor/boot are written: user data is kept.
# Writes (order from ref FLASHING.md): system vendor userdata cache oem(metadata) boot. Never touches aboot/persist/modem/GPT.
# Does NOT reboot. Prints VERIFY OK only if every written range matches.
set -euo pipefail
S="$(cd "$1" && pwd)"; L="${TSV_LOADER:-$HOME/ThinkSmartView/image/prog_emmc_firehose_8953_ddr.mbn}"   # firehose from stock CD-18781Y firmware
E=(${TSV_EDL:-$HOME/edl-venv/bin/python $HOME/edl/edl.py} "--loader=$L")   # bkerler/edl
RB="$S/readback"; mkdir -p "$RB"; LOG="$S/flash.log"; : > "$LOG"
lsusb | grep -q 05c6:9008 || { echo "device not in EDL"; exit 1; }
(cd "$S" && sha256sum -c --quiet SHA256SUMS) || { echo "image set hash mismatch"; exit 1; }
declare -A PART=( [system.img]=system [vendor.img]=vendor [userdata-wipe.img]=userdata [cache-wipe.img]=cache [metadata-wipe.img]=oem [boot.img]=boot )
FILES="system.img vendor.img userdata-wipe.img cache-wipe.img metadata-wipe.img boot.img"
[ -f "$S/userdata-wipe.img" ] || { FILES="system.img vendor.img boot.img"; echo "UPDATE set: keeping userdata/cache/metadata"; }
for f in $FILES; do
  p=${PART[$f]}; echo "== write $p <- $f $(date +%T)" | tee -a "$LOG"
  "${E[@]}" w "$p" "$S/$f" >> "$LOG" 2>&1 || { echo "WRITE FAILED $p"; exit 1; }
done
bad=0
for f in $FILES; do
  p=${PART[$f]}; "${E[@]}" r "$p" "$RB/$p.img" >> "$LOG" 2>&1 || { echo "READ FAILED $p"; exit 1; }
  if [[ $f == *-wipe.img ]]; then
    read -r len want < <(awk -F'\t' -v n="$f" '$1==n{print $2, $3}' "$S/EXPANDED.tsv")
  else
    len=$(stat -c %s "$S/$f"); want=$(sha256sum "$S/$f" | cut -d' ' -f1)
  fi
  got=$(head -c "$len" "$RB/$p.img" | sha256sum | cut -d' ' -f1)
  if [ "$got" = "$want" ]; then echo "verify $p OK ($len bytes)"; else echo "verify $p MISMATCH"; bad=1; fi
done
rm -rf "$RB"
[ $bad = 0 ] && echo "VERIFY OK" || { echo "VERIFY FAILED - do not reboot"; exit 1; }
