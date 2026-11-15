#!/usr/bin/env bash
# Run a command (or an interactive shell) inside the tsv-builder podman container.
#   /android  = ~/android-tsv  (LineageOS source tree, ~300 GB)
#   /cache    = ~/.cache/tsv-ccache
#   /work     = this project folder (backups, tools, ref/)
# Usage: tools/builder.sh                 -> interactive bash
#        tools/builder.sh 'repo sync ...'  -> run a command in /android
# Image: built from ref/tsv-lineage/Dockerfile:  podman build --build-arg BUILDER_UID=$(id -u) --build-arg BUILDER_GID=$(id -g) -t tsv-builder ref/tsv-lineage
set -eu
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
TTY=(); [ -t 0 ] && TTY=(-it)
exec podman run --rm "${TTY[@]}" --userns=keep-id --init \
  --ulimit nofile=1048576:1048576 \
  -v "$HOME/android-tsv:/android:z" -v "$HOME/.cache/tsv-ccache:/cache:z" -v "$PROJ:/work:z" \
  -e GIT_CONFIG_COUNT=3 -e GIT_CONFIG_KEY_0=user.name -e GIT_CONFIG_VALUE_0=tsv-builder -e GIT_CONFIG_KEY_1=user.email -e GIT_CONFIG_VALUE_1=builder@localhost -e GIT_CONFIG_KEY_2=color.ui -e GIT_CONFIG_VALUE_2=false \
  -e USE_CCACHE=1 -e CCACHE_EXEC=/usr/bin/ccache \
  -w /android tsv-builder bash -lc "${1:-exec bash}"
