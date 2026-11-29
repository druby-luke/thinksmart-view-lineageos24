#!/usr/bin/env bash
# Try a Mesa driver build on the device without flashing: bind-mount a test libgallium_dri.so over
# /vendor/lib64/libgallium_dri.so (same SELinux label). Only processes started afterwards load it;
# a reboot always brings the flashed library back.
# Usage: tools/mesa-overlay.sh on <libgallium_dri.so>  |  off  |  status
# Restart the apps you test afterwards (the runner force-stops its app; Kiosk Satellite needs kill -9).
# SurfaceFlinger and system_server keep the library they loaded at boot.
set -euo pipefail
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
V=/vendor/lib64/libgallium_dri.so; T=/data/local/tmp/libgallium_dri-test.so
adb root >/dev/null 2>&1; adb wait-for-device
case "${1:-status}" in
  on)
    [ -f "${2:-}" ] || { echo "usage: $0 on <libgallium_dri.so>"; exit 2; }
    S "grep -q ' $V ' /proc/mounts && umount $V" || true
    adb push "$2" $T >/dev/null
    S "chcon \$(ls -Z $V | cut -d' ' -f1) $T; chmod 644 $T; mount --bind $T $V"
    ;;
  off)
    S "grep -q ' $V ' /proc/mounts && umount $V; rm -f $T" || true
    ;;
esac
if S "grep -q ' $V ' /proc/mounts && echo y" | grep -q y; then
  echo "overlay ON: $V <- $T ($(S sha256sum $V | cut -c1-16))"
else
  echo "overlay off: $V is the flashed library ($(S sha256sum $V | cut -c1-16))"
fi
