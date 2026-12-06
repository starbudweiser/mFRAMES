#!/bin/zsh
# Régénère l'icône : mREVIEW_1024.png et mREVIEW.icns (build_app.sh se sert de mREVIEW.icns).
set -euo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d)
swift make_icon.swift mREVIEW_1024.png
mkdir "$T/icon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s mREVIEW_1024.png --out "$T/icon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) mREVIEW_1024.png --out "$T/icon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$T/icon.iconset" -o mREVIEW.icns
rm -rf "$T"
echo "OK : assets/mREVIEW_1024.png, assets/mREVIEW.icns"
