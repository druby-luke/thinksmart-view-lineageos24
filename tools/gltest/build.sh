#!/usr/bin/env bash
# Builds the native GL test programs in tools/gltest/ with the Android NDK from the Flutter container
# on the build PC (podman volume flutter-tsv-sdk), and pushes them to the device (/data/local/tmp).
# Usage: tools/gltest/build.sh [name, default msrtt_test]
set -euo pipefail
P="$(cd "$(dirname "$0")/../.." && pwd)"
. "$P/tools/local.env"; export ANDROID_SERIAL
N="${1:-msrtt_test}"
R="$TSV_RROOT/gltest"
ssh -i "$TSV_KEY" "$TSV_HOST" "mkdir -p $R"
scp -q -i "$TSV_KEY" "$P/tools/gltest/$N.c" "$TSV_HOST:$R/"
ssh -i "$TSV_KEY" "$TSV_HOST" "podman run --rm -v $R:/src:Z -v flutter-tsv-sdk:/opt/android-sdk-linux localhost/flutter-tsv:3.44.6 bash -c '
  CC=\$(ls -d /opt/android-sdk-linux/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin | tail -1)/aarch64-linux-android34-clang
  \$CC -O2 -Wall -o /src/$N /src/$N.c -lEGL -lGLESv3'"
scp -q -i "$TSV_KEY" "$TSV_HOST:$R/$N" "$P/tools/gltest/$N.bin"
adb push "$P/tools/gltest/$N.bin" "/data/local/tmp/$N" >/dev/null && adb shell chmod 755 "/data/local/tmp/$N"
echo "built and pushed /data/local/tmp/$N"
