#!/bin/zsh
# Logique du script After Effects (objets simulés) contre le vrai pont local.
cd "$(dirname "$0")/.."
BIN="${1:-mREVIEW DEV.app/Contents/MacOS/mREVIEW}"
D=$(mktemp -d); mkdir -p "$D/mREVIEW"; rm -f /tmp/mreview-bridge-stop
MREVIEW_DEMO_SELECT=spot MREVIEW_DEMO=1 MREVIEW_NO_KEYCHAIN=1 MREVIEW_DATA_DIR="$D/mREVIEW" MREVIEW_BRIDGE_PORT=$((30000 + RANDOM % 20000)) "$BIN" --bridge-demo 60 > "$D/log" 2>&1 &
sleep 4
node tests/after_effects_mock_test.js "$D"; rc=$?
touch /tmp/mreview-bridge-stop; wait; rm -rf "$D" /tmp/mreview-bridge-stop
exit $rc
