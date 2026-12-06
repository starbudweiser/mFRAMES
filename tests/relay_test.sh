#!/bin/zsh
# Essai du relais : lance mreview-relay en local, puis hôte et client passent par lui (sans fenêtre).
cd "$(dirname "$0")/.."
BIN="${1:-mREVIEW DEV.app/Contents/MacOS/mREVIEW}"
PORT=$((20000 + RANDOM % 20000))
python3 relay/mreview-relay.py --host 127.0.0.1 --port $PORT >/tmp/mreview-relay.log 2>&1 &
RP=$!; sleep 1
"$BIN" --selftest-relay 127.0.0.1:$PORT; rc=$?
kill $RP 2>/dev/null
exit $rc
