#!/bin/zsh
# Construit mREVIEW.app : signée par le certificat local stable puis installée dans ~/Applications/Applications Personnelles.
#   DEV=1       : édition de développement « mREVIEW DEV.app » (bundle id …dev, données à part), dans le dossier du projet, non installée.
#   NO_INSTALL=1 : ne pas installer.   UNIVERSAL=1 : arm64 + x86_64 (publication).   VERSION=x.y.z : version.
set -euo pipefail
cd "$(dirname "$0")"
TOOLS=/Volumes/SKYRIM/TOOLS
VERSION="${VERSION:-$( (git tag --list 'v[0-9]*' --sort=-v:refname 2>/dev/null || true) | head -1 | sed 's/^v//')}"
VERSION="${VERSION:-0.1.0}"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
EXEC="mREVIEW"; EXTRA=""
if [ -n "${DEV:-}" ]; then APP="mREVIEW DEV.app"; ID="fr.stephan.mreview.dev"; NAME="mREVIEW DEV"; OPT=(-Onone -g)
elif [ -n "${BRIDGE:-}" ]; then
  # version passerelle : ancien nom et ancien identifiant, pour que l'ancienne mise à jour automatique l'accepte ; elle installe mREVIEW (Sources/Transition.swift)
  APP="mFRAMES.app"; ID="fr.stephan.mframes"; NAME="mFRAMES"; EXEC="mFRAMES"; OPT=(-O)
  EXTRA='<key>MReviewTransition</key><true/><key>SkyrimUpdateAcceptBundleID</key><string>fr.stephan.mreview</string>'
else APP="mREVIEW.app"; ID="fr.stephan.mreview"; NAME="mREVIEW"; OPT=(-O); fi
DEST="${MREVIEW_INSTALL_DIR:-$HOME/Applications/Applications Personnelles}"

# fichiers communs : Socle et mise à jour automatique, recopiés à chaque build
[ -f "$TOOLS/DESIGN/Socle/swift/Socle.swift" ] && cp "$TOOLS/DESIGN/Socle/swift/Socle.swift" Sources/Socle.swift
for f in Updater.swift UpdaterView.swift; do [ -f "/Volumes/OWC 6To/TAF/DEV/_TOOLS/shared/$f" ] && cp "/Volumes/OWC 6To/TAF/DEV/_TOOLS/shared/$f" Sources/$f; done
[ -f assets/mREVIEW.icns ] || ./assets/make_icon.sh

rm -rf "$APP" build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build
ARCHS=(arm64); [ -n "${UNIVERSAL:-}" ] && ARCHS=(arm64 x86_64)
for arch in $ARCHS; do
  swiftc $OPT -swift-version 5 -target $arch-apple-macos14.0 -o build/mREVIEW-$arch Sources/*.swift
done
if [ ${#ARCHS[@]} -gt 1 ]; then lipo -create build/mREVIEW-arm64 build/mREVIEW-x86_64 -output "$APP/Contents/MacOS/$EXEC"; else cp build/mREVIEW-arm64 "$APP/Contents/MacOS/$EXEC"; fi

sed -e "s/__ID__/$ID/g" -e "s/__NAME__/$NAME/g" -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" -e "s|__EXEC__|$EXEC|g" -e "s|__EXTRA__|$EXTRA|g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp assets/mREVIEW.icns "$APP/Contents/Resources/AppIcon.icns"
for l in Resources/*.lproj; do cp -R "$l" "$APP/Contents/Resources/"; done
# modules d'intégration (Resolve, After Effects, Premiere Pro, Final Cut Pro) et relais auto-hébergeable, à portée de l'utilisateur
rm -rf "$APP/Contents/Resources/Integrations" "$APP/Contents/Resources/Relay" "$APP/Contents/Resources/Web"
cp -R web "$APP/Contents/Resources/Web"
cp -R integrations "$APP/Contents/Resources/Integrations"; cp -R relay "$APP/Contents/Resources/Relay"
rm -rf build

SIGN="/Volumes/OWC 6To/TAF/DEV/_TOOLS/sign_app.sh"
if [ -x "$SIGN" ]; then "$SIGN" "$APP"; else codesign --force --deep -s - "$APP"; fi
echo "OK : $APP"

if [ -z "${DEV:-}" ] && [ -z "${NO_INSTALL:-}" ]; then
  mkdir -p "$DEST"
  osascript -e "tell application id \"$ID\" to quit" 2>/dev/null || true
  rm -rf "$DEST/$APP"
  cp -R "$APP" "$DEST/"
  echo "Installée : $DEST/$APP"
fi
