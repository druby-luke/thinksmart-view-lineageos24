#!/usr/bin/env bash
# Night Light A/B on the running build: 2x (Night Light on, Night Light off) of the TsvBench scenes
# list, anim, canvas, layers. Checks that Night Light really is in the requested state
# (dumpsys color_display "Activated"), prints fps / missed vsyncs per scene, and restores the
# original Night Light state at the end.
# Usage: tools/nlab.sh <tag>   -> tests/reports/tsvbench/nlab-<tag>/
set -u
. "$(dirname "$0")/lib.sh"
T="${1:?tag}"
O="$TSV_P/tests/reports/tsvbench/nlab-$T"; mkdir -p "$O"; LOG="$O/summary.txt"
adb_ready
act() { S dumpsys color_display | grep -m1 Activated | awk '{print $2}'; }
NL0=$(S settings get secure night_display_activated)
on_exit "S settings put secure night_display_activated ${NL0:-0}"
stayon
for r in 1 2; do for nl in 1 0; do
  S settings put secure night_display_activated $nl; sleep 3
  want=$([ $nl = 1 ] && echo true || echo false); a=$(act)
  if [ "$a" != "$want" ]; then   # the setting alone is not proof: retoggle once
    S settings put secure night_display_activated $((1 - nl)); sleep 2
    S settings put secure night_display_activated $nl; sleep 3; a=$(act); fi
  OUTDIR="$O" "$TSVBENCH_RUNNER" "nlab-$T-$r-nl$nl" --no-install --scenes list,anim,canvas,layers > "$O/run-$r-$nl.txt" 2>&1
  say "$T run$r nl=$nl active=$a $(grep -E '^(list|anim|canvas|layers) +[0-9]' "$O/run-$r-$nl.txt" | awk '{printf "%s=%s/%s ", $1, $2, $4}')"
done; done
