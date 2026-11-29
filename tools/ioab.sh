#!/usr/bin/env bash
# I/O scheduler A/B on the same boot: foreground app starts and UI jank while a heavy write+read
# load runs in Android's blkio "background" group (where task profiles put background work).
# Usage: tools/ioab.sh <tag> ["mq-deadline bfq mq-deadline bfq"]
# Output: tests/reports/ioab/<tag>.txt (restores the original scheduler at the end)
set -u
T="${1:?tag}"; ORDER="${2:-mq-deadline bfq mq-deadline bfq}"
P="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$P/tools/local.env" ] && . "$P/tools/local.env"; export ANDROID_SERIAL
L="$P/tests/reports/ioab/$T.txt"; mkdir -p "$(dirname "$L")"
S() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
Q=/sys/block/mmcblk0/queue/scheduler
adb root >/dev/null 2>&1; adb wait-for-device
ORIG=$(S cat $Q | grep -oE '\[[a-z-]+\]' | tr -d '[]')
BG=$(S 'for d in /dev/blkio/background /sys/fs/cgroup/blkio/background; do [ -d $d ] && echo $d && break; done')
echo "tag=$T order=$ORDER scheduler was $ORIG, background group ${BG:-none}  $(S getprop ro.build.date)" | tee "$L"
# background load: 4 writers + 2 readers (256 MB files, direct I/O, so the page cache does not hide it)
load_start() {
  S "rm -f /data/local/tmp/ioab-*; i=0; while [ \$i -lt 2 ]; do dd if=/dev/zero of=/data/local/tmp/ioab-r\$i bs=1M count=256 2>/dev/null; i=\$((i+1)); done; sync"
  S "cat > /data/local/tmp/ioab.sh <<'EOS'
#!/system/bin/sh
[ -n \"\$2\" ] && echo \$\$ > \$2/cgroup.procs 2>/dev/null; echo \$\$ > \$2/tasks 2>/dev/null
while true; do
  case \$1 in
    w) dd if=/dev/zero of=/data/local/tmp/ioab-w\$\$ bs=1M count=128 oflag=direct 2>/dev/null; rm -f /data/local/tmp/ioab-w\$\$ ;;
    r) dd if=/data/local/tmp/ioab-r\$3 of=/dev/null bs=1M iflag=direct 2>/dev/null ;;
  esac
done
EOS
chmod 755 /data/local/tmp/ioab.sh"
  for i in 1 2 3 4; do adb shell "nohup /data/local/tmp/ioab.sh w $BG >/dev/null 2>&1 &"; done
  for i in 0 1; do adb shell "nohup /data/local/tmp/ioab.sh r $BG $i >/dev/null 2>&1 &"; done
  sleep 5
}
load_stop() { S "pkill -f ioab[.]sh; sleep 1; pkill -x dd; rm -f /data/local/tmp/ioab-*" ; }
S svc power stayon true; S input keyevent KEYCODE_WAKEUP
for sch in $ORDER; do
  S "echo $sch > $Q"; [ "$sch" = bfq ] && S "echo 0 > /sys/block/mmcblk0/queue/iosched/slice_idle"
  now=$(S cat $Q | grep -oE '\[[a-z-]+\]')
  S 'echo 3 > /proc/sys/vm/drop_caches'; sleep 2
  echo "== $sch ($now), idle:" | tee -a "$L"
  "$P/tools/launch-test.sh" 2>&1 | sed 's/^/  /' | tee -a "$L"
  load_start
  echo "   under background I/O load:" | tee -a "$L"
  "$P/tools/launch-test.sh" 2>&1 | sed 's/^/  /' | tee -a "$L"
  "$P/tools/jank-test.sh" 2>&1 | grep -iE "jank|percentile|frames" | head -10 | sed 's/^/  /' | tee -a "$L"
  load_stop
done
S "echo $ORIG > $Q"; S svc power stayon false
echo "scheduler restored to $(S cat $Q)" | tee -a "$L"
