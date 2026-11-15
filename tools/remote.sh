#!/usr/bin/env bash
# Run a command inside the tsv-builder container on a remote build host over SSH.
#   Configure:  export TSV_HOST=user@buildhost  TSV_KEY=~/.ssh/id_ed25519  TSV_RROOT=/path/with/350GB/free/tsv
#   remote layout: $TSV_RROOT/android-tsv (source), ccache/, work/ (synced tools + firmware)
# Usage: tools/remote.sh 'cmd in /android' | tools/remote.sh --host 'cmd on host' | tools/remote.sh --push
set -eu
HOST=${TSV_HOST:?set TSV_HOST=user@host}; KEY=${TSV_KEY:-$HOME/.ssh/id_ed25519}; RROOT=${TSV_RROOT:?set TSV_RROOT}
SSH=(ssh -i "$KEY" -o BatchMode=yes -o ServerAliveInterval=30 "$HOST")
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
  --host) shift; exec "${SSH[@]}" "$1";;
  --push) "${SSH[@]}" "mkdir -p $RROOT/work/private $RROOT/android-tsv $RROOT/ccache"
          rsync -a --delete -e "ssh -i $KEY -o BatchMode=yes" "$PROJ/tools" "$HOST:$RROOT/work/"
          [ -d "$PROJ/private/firmware" ] && rsync -a --delete -e "ssh -i $KEY -o BatchMode=yes" "$PROJ/private/firmware" "$HOST:$RROOT/work/private/"
          echo pushed; exit 0;;
esac
exec "${SSH[@]}" "podman run --rm --userns=keep-id --init --ulimit nofile=1048576:1048576 \\
  -v $RROOT/android-tsv:/android:z -v $RROOT/ccache:/cache:z -v $RROOT/work:/work:z \\
  -e GIT_CONFIG_COUNT=2 -e GIT_CONFIG_KEY_0=user.name -e GIT_CONFIG_VALUE_0=tsv-builder \\
  -e GIT_CONFIG_KEY_1=user.email -e GIT_CONFIG_VALUE_1=builder@localhost \\
  -e USE_CCACHE=1 -e CCACHE_EXEC=/usr/bin/ccache -e CCACHE_DIR=/cache/ccache -w /android tsv-builder bash -lc $(printf '%q' "$1")"
