#!/bin/sh
# Beszel hub entrypoint.
set -eu

DATA_DIR="${DATA_DIR:-/beszel_data}"
PORT="${PORT:-8090}"

mkdir -p "$DATA_DIR"

# The binary lives on PATH rather than at / as it does upstream, so the data
# directory has to be named explicitly: PocketBase resolves its default relative
# to the executable and would otherwise write beside the binary, off the volume.
echo "[beszel] data dir: $DATA_DIR"
echo "[beszel] listening on 0.0.0.0:$PORT"

# Behind the exec: the configurator polls the hub's own API, so running it first
# would burn the health-check window waiting for a server that has not started.
/usr/local/bin/configure-hub.sh &

exec beszel serve --dir "$DATA_DIR" --http="0.0.0.0:${PORT}"
