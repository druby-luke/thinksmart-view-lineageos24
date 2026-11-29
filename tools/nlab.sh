#!/usr/bin/env bash
# Night Light A/B on the running build: 2x (Night Light on, Night Light off) of the TsvBench scenes
# list, anim, canvas, layers. Checks that Night Light really is in the requested state
# (dumpsys color_display "Activated"), prints fps / missed vsyncs per scene, and leaves Night Light on.
# Usage: tools/nlab.sh <tag>   -> tests/reports/tsvbench/nlab-<tag>/
set -u
T="${1:?tag}"; P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
R="${TSVBENCH_RUNNER:-$HOME/Projects/thinksmart-release-staging/pr/tsvbench/run-tsvbench.sh}"
O="$P/tests/reports/tsvbench/nlab-$T"; mkdir -p "$O"
act() { adb shell dumpsys color_display | grep -m1 Activated | awk '{print $2}' | tr -d '\r'; }
adb shell svc power stayon true; adb shell input keyevent KEYCODE_WAKEUP
for r in 1 2; do for nl in 1 0; do
  adb shell settings put secure night_display_activated $nl; sleep 3
  want=$([ $nl = 1 ] && echo true || echo false); a=$(act)
  if [ "$a" != "$want" ]; then   # setting alone is not proof: retoggle once
    adb shell settings put secure night_display_activated $((1 - nl)); sleep 2
    adb shell settings put secure night_display_activated $nl; sleep 3; a=$(act); fi
  OUTDIR="$O" "$R" "nlab-$T-$r-nl$nl" --no-install --scenes list,anim,canvas,layers > "$O/run-$r-$nl.txt" 2>&1
  echo "$T run$r nl=$nl active=$a $(grep -E '^(list|anim|canvas|layers) +[0-9]' "$O/run-$r-$nl.txt" | awk '{printf "%s=%s/%s ", $1, $2, $4}')" | tee -a "$O/summary.txt"
done; done
adb shell settings put secure night_display_activated 1; adb shell svc power stayon false
