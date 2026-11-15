# Building it yourself

Requirements: x86-64 Linux, **≥350 GB** free (case-sensitive filesystem), podman or docker, ≥32 GB RAM recommended (with 16–24 GB: add swap and use `-j` lower).
Reference times: first build ~3h40 on a Ryzen 7 7700 (8 threads, 46 GB); incremental builds 5–10 minutes thanks to ccache.

## 1. Builder container
```bash
git clone -b tsv-dev --recurse-submodules https://github.com/druby-luke/tsv-lineage.git ref/tsv-lineage
podman build --build-arg BUILDER_UID=$(id -u) --build-arg BUILDER_GID=$(id -g) -t tsv-builder ref/tsv-lineage
mkdir -p ~/android-tsv ~/.cache/tsv-ccache
tools/builder.sh            # shell in the container (/android = ~/android-tsv)
```
On a separate build PC over SSH: set `TSV_HOST`, `TSV_KEY`, `TSV_RROOT` and use `tools/remote.sh` (same commands, executed remotely).

## 2. Sources (in the container)
```bash
repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 --git-lfs
mkdir -p .repo/local_manifests device/lenovo
cp -a /work/ref/tsv-lineage device/lenovo/thinksmart
cp device/lenovo/thinksmart/manifests/thinksmart.xml .repo/local_manifests/
repo sync -c --no-tags --no-clone-bundle -j4 --retry-fetches=5     # ~200 GB; NOT -j8 (AOSP rate limit: RESOURCE_EXHAUSTED)
bash device/lenovo/thinksmart/tools/apply-patches.sh "$PWD"        # once, on clean projects
```

## 3. Firmware from your own device
Read `modem` and `vendor` from your EDL backup (or `edl r modem modem.img`, `edl r vendor vendor.img`), download the speaker DSP file from [kaechele's postmarketOS vendor repo](https://gitlab.com/kaechele/postmarketos-vendor-lenovo-cd-18781y) (`sound/tas5728m_dsp_lenovo_cd-18781y.bin`) and:
```bash
bash device/lenovo/thinksmart/tools/extract-firmware.sh --stock modem.img vendor.img tas5728m_dsp_lenovo_cd-18781y.bin device/lenovo/thinksmart/firmware
```
The script checks all 29 files against `config/firmware.sha256`.

## 4. lk2nd (signed)
```bash
git clone https://github.com/msm8916-mainline/lk2nd.git && cd lk2nd
# requires: gcc-arm-none-eabi, device-tree-compiler, libfdt-dev, python3 + pip: pycryptodome pyasn1-modules
make SIGN_BOOTIMG=1 LK2ND_QCDTBS= DEBUG=0 TOOLCHAIN_PREFIX=arm-none-eabi- lk2nd-msm8953
# result: build-lk2nd-msm8953/lk2nd.img (must end in SEANDROIDENFORCE)
```
(Ubuntu's `python3-pycryptodome` provides `Cryptodome`, not `Crypto`: install via pip.)

## 5. Build + image set
```bash
source build/envsetup.sh && lunch lineage_thinksmart cp2a userdebug
m -j8 bootimage recoveryimage systemimage vendorimage
cp /path/to/lk2nd.img /work/lk2nd.img
bash /work/tools/make-flash-images.sh build1           # clean: incl. userdata/cache/metadata wipe images
bash /work/tools/make-flash-images.sh build2 update    # update: only boot/system/vendor
```
Output: `/work/flash-images-<tag>/` with `SHA256SUMS`, `EXPANDED.tsv` (expanded hashes for readback) and `DEVICE-COMMIT`.

## Known build pitfalls
- `hardware/sony/timekeep` patch 0001 is already upstream (`f6b2914`). Removed in our `tsv-dev`.
- `adb shell` joins arguments with spaces: in scripts, pass compound commands as **one** string.
