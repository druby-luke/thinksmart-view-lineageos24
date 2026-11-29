#!/usr/bin/env bash
# Wi-Fi long-run test that runs ON the device (the laptop can disconnect). Every INTERVAL seconds:
# gateway ping (ok / latency), signal and bitrates (iw), association state, plus a count of
# wlan/ath10k error lines in the kernel log. Stops by itself after HOURS.
# Note: ath10k reports no tx bitrate, and rx bitrate is the last received frame (often a 6 Mbit/s
# beacon when idle), so the bitrate columns are not a throughput measure.
# Usage: tools/wifisoak.sh start [hours=24] [interval=30] | status | stop | collect <tag>
# Output (collect): tests/reports/wifisoak/<tag>.csv + summary.txt
set -u
. "$(dirname "$0")/lib.sh"; P="$TSV_P"
D=/data/local/tmp/wifisoak; CSV=$D/wifisoak.csv
adb_ready
case "${1:-status}" in
start)
  H="${2:-24}"; I="${3:-30}"
  S "mkdir -p $D"
  cat > "$P/tests/.wifisoak-device.sh" <<EOF
#!/system/bin/sh
# device side of tools/wifisoak.sh
end=\$((\$(date +%s) + $H * 3600))
echo "time,ping_ok,rtt_ms,signal_dbm,rx_mbps,tx_mbps,connected,wifi_err_total" > $CSV
while [ \$(date +%s) -lt \$end ]; do
  gw=\$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* via \([0-9.]*\).*/\1/p')
  r=\$(ping -c 1 -W 2 \${gw:-1.1.1.1} 2>/dev/null | sed -n 's/.*time=\([0-9.]*\).*/\1/p')
  l=\$(iw dev wlan0 link 2>/dev/null)
  sig=\$(echo "\$l" | sed -n 's/.*signal: \(-*[0-9]*\).*/\1/p')
  rx=\$(echo "\$l" | sed -n 's/.*rx bitrate: \([0-9.]*\).*/\1/p')
  tx=\$(echo "\$l" | sed -n 's/.*tx bitrate: \([0-9.]*\).*/\1/p')
  c=\$(echo "\$l" | grep -c '^Connected')
  e=\$(dmesg | grep -ciE 'ath10k.*(error|fail|timeout|crash)|wlan0.*(deauth|disassoc)')
  echo "\$(date +%F_%T),\$([ -n "\$r" ] && echo 1 || echo 0),\$r,\$sig,\$rx,\$tx,\$c,\$e" >> $CSV
  sleep $I
done
EOF
  adb push "$P/tests/.wifisoak-device.sh" $D/run.sh >/dev/null; rm -f "$P/tests/.wifisoak-device.sh"
  S "chmod 755 $D/run.sh; nohup $D/run.sh > /dev/null 2>&1 &"
  sleep 3; S "head -2 $CSV"
  echo "started: $H h, every $I s (device-side, survives laptop disconnects; not a reboot)"
  ;;
status)
  n=$(S "wc -l < $CSV"); echo "samples: $((${n:-1} - 1)); running: $(S "pgrep -f 'wifisoak/run[.]sh' >/dev/null && echo yes || echo no")"
  S "tail -3 $CSV"
  ;;
stop) S "pkill -f 'wifisoak/run[.]sh'"; echo stopped ;;
collect)
  T="${2:?tag}"; O="$P/tests/reports/wifisoak"; mkdir -p "$O"
  adb pull $CSV "$O/$T.csv" >/dev/null
  awk -F, 'NR>1 {n++; ok+=$2; if ($2==1) {r[++k]=$3}; if ($4!="") {s+=$4; m++; if (min==""||$4<min) min=$4};
     if ($7==0) dis++; if (NR==2) e0=$8; e1=$8; if ($2==0) {miss++; if (prev==1 || prev=="") outs++}; prev=$2}
     END {asort(r); printf "samples %d, gateway reachable %.2f %%, outages %d (%d missed samples), not associated %d samples\n", n, 100*ok/n, outs, miss, dis;
          if (k) printf "ping rtt median %.1f ms, p95 %.1f ms, max %.1f ms\n", r[int(k/2)+1], r[int(k*0.95)+1], r[k];
          if (m) printf "signal avg %.0f dBm, worst %d dBm\n", s/m, min;
          printf "wifi error lines in dmesg during the run: %d\n", e1-e0}' "$O/$T.csv" | tee "$O/$T-summary.txt"
  ;;
esac
