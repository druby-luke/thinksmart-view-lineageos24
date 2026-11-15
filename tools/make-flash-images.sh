#!/usr/bin/env bash
# Build the flashable image set from a finished build (BUILDING.md steps 6-9 of ref/tsv-lineage).
# Runs INSIDE the tsv-builder container (cwd /android), e.g.:  tools/remote.sh 'bash /work/tools/make-flash-images.sh build1'
# Inputs : /work/lk2nd.img (signed lk2nd, from private/lk2nd-msm8953-*.img)
# Output : /work/flash-images-<tag>/{boot,system,vendor,userdata-wipe,cache-wipe,metadata-wipe}.img + SHA256SUMS + EXPANDED.tsv
set -euo pipefail
TAG="${1:?tag}"
MODE="${2:-clean}"   # clean = incl. wipe images | update = boot/system/vendor only (keeps data)
source build/envsetup.sh >/dev/null 2>&1
lunch lineage_thinksmart cp2a userdebug >/dev/null 2>&1
[ "$MODE" = update ] || m -j8 userdataimage cacheimage
PRODUCT="$PWD/out/target/product/thinksmart"
FLASH="/work/flash-images-$TAG"
export PATH="$PWD/out/host/linux-x86/bin:$PATH"
[ ! -e "$FLASH" ] || { echo "refusing: $FLASH exists"; exit 1; }
mkdir -p "$FLASH"
DTB="$PRODUCT/obj/KERNEL_OBJ/arch/arm64/boot/dts/qcom/apq8053-lenovo-cd-18781y.dtb"

python3 device/lenovo/thinksmart/tools/prepare-boot.py --lk2nd /work/lk2nd.img \
  --payload "$PRODUCT/boot.img" --dtb "$DTB" --output "$FLASH/boot.img"
simg2img "$PRODUCT/system.img" "$FLASH/system.img"
simg2img "$PRODUCT/vendor.img" "$FLASH/vendor.img"

if [ "$MODE" != update ]; then
# userdata with FBE + verity features
simg2img "$PRODUCT/userdata.img" "$PRODUCT/userdata-fbe.raw.img"
tune2fs -O encrypt,verity "$PRODUCT/userdata-fbe.raw.img"
e2fsck -f -n "$PRODUCT/userdata-fbe.raw.img"
img2simg "$PRODUCT/userdata-fbe.raw.img" "$FLASH/userdata-wipe.img"
rm -- "$PRODUCT/userdata-fbe.raw.img"
cp "$PRODUCT/cache.img" "$FLASH/cache-wipe.img"
mkdir "$PRODUCT/empty-metadata"
mkuserimg_mke2fs -s -T 0 -I 256 -L metadata "$PRODUCT/empty-metadata" "$FLASH/metadata-wipe.img" ext4 /metadata 104857600 \
  "$PRODUCT/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin"
rmdir "$PRODUCT/empty-metadata"

# expanded sizes + hashes of the sparse wipe images (for readback verification of the written range)
for image in userdata cache metadata; do
  raw="$PRODUCT/$image-readback.raw.img"
  simg2img "$FLASH/$image-wipe.img" "$raw"
  printf '%s\t%s\t%s\n' "$image-wipe.img" "$(stat -c %s "$raw")" "$(sha256sum "$raw" | cut -d' ' -f1)" >> "$FLASH/EXPANDED.tsv"
  rm -- "$raw"
done
fi
# size sanity vs. partitions
for p in boot:33554432 system:1610612736 vendor:402653184; do
  f="$FLASH/${p%%:*}.img"; s=$(stat -c %s "$f"); [ "$s" -le "${p##*:}" ] || { echo "TOO BIG: $f $s"; exit 1; }
  echo "${p%%:*}.img $s bytes (partition ${p##*:})"
done
(cd "$FLASH" && sha256sum *.img > SHA256SUMS)
git -C device/lenovo/thinksmart log --oneline -1 > "$FLASH/DEVICE-COMMIT"
grep -m1 LINEAGE_VERSION out/soong/build.lineage_thinksmart.ninja 2>/dev/null >/dev/null || true
cat "$FLASH/SHA256SUMS"; [ -f "$FLASH/EXPANDED.tsv" ] && cat "$FLASH/EXPANDED.tsv"
echo "DONE $FLASH"
