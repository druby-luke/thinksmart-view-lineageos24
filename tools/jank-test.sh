#!/usr/bin/env bash
# Reproducible UI smoothness test: scroll Settings + open/close app drawer, report janky frames from gfxinfo.
# Usage: ANDROID_SERIAL=<serial> tools/jank-test.sh <label>
set -u; L="${1:-run}"; S(){ adb shell "$@" 2>/dev/null | tr -d '\r'; }
S input keyevent KEYCODE_WAKEUP; S wm dismiss-keyguard; sleep 1
run(){ local pkg=$1; shift; S dumpsys gfxinfo "$pkg" reset >/dev/null; "$@"
  S dumpsys gfxinfo "$pkg" | grep -E 'Total frames rendered|Janky frames:|50th percentile|90th percentile|99th percentile' | grep -v legacy | sed "s/^/  $pkg: /"; }
settings_scroll(){ S am start -W -n com.android.settings/.Settings >/dev/null; sleep 2
  for i in 1 2 3 4; do S input swipe 400 1000 400 250 300; sleep 0.7; S input swipe 400 250 400 1000 300; sleep 0.7; done; S input keyevent KEYCODE_HOME; sleep 1; }
drawer(){ for i in 1 2 3 4; do S input swipe 400 1100 400 300 250; sleep 1.2; S input keyevent KEYCODE_BACK; sleep 1.2; done; }
echo "== jank-test $L $(date +%T)"
run com.android.settings settings_scroll
run com.android.launcher3 drawer
echo "  gpu trans: $(S cat /sys/class/devfreq/1c00000.gpu/trans_stat | tail -1)"
