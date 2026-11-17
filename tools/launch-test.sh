#!/usr/bin/env bash
# Cold app-launch times (am start -W -S TotalTime, falls back to WaitTime e.g. for Settings on A17), 3 runs each, median reported. Extra apps: EXTRA_APPS="pkg/.Activity ..."
set -u; S(){ adb shell "$@" 2>/dev/null | tr -d '\r'; }
for c in com.android.settings/.homepage.SettingsHomepageActivity org.lineageos.glimpse/.MainActivity ${EXTRA_APPS:-}; do
  p=${c%%/*}; t=()
  for i in 1 2 3; do sleep 1; t+=($(S am start -W -S --activity-clear-task -n $c | awk '/TotalTime/{t=$2} /WaitTime/{w=$2} END{print (t!=""?t:w)}')); S input keyevent KEYCODE_HOME; sleep 1; done
  printf '%-45s %s ms (runs: %s)\n' "$p" "$(printf '%s\n' "${t[@]}" | sort -n | sed -n 2p)" "${t[*]}"
done
