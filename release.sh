#!/bin/bash
# Publie une version de mREVIEW : build universel, notarisation (Developer ID), release GitHub avec deux paquets :
#   mREVIEW.zip : l'appli (celle que les installations neuves et mREVIEW lui-même récupèrent) ;
#   mFRAMES.zip : la version « passerelle » (ancien nom et identifiant) que l'ancienne mise à jour automatique de mFRAMES installe ;
#                 elle installe mREVIEW.zip et se supprime (Sources/Transition.swift). À garder dans les releases tant que des mFRAMES 1.x circulent.
# Notes : changelogs/mREVIEW_<version>.txt (4 langues). Usage : ./release.sh [version]  (tag v<version>). À lancer sur demande seulement.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${1:-1.6.0}"
NOTARIZE="/Volumes/OWC 6To/TAF/DEV/_TOOLS/notarize_app.sh"
DIST="$(mktemp -d)"
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "release : modifications non commitées" >&2; exit 1; }
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "release : pas synchronisé avec origin/main (push manquant)" >&2; exit 1; }
./tests/check_l10n.sh
VERSION="$VERSION" UNIVERSAL=1 NO_INSTALL=1 ./build_app.sh
APP_ENTITLEMENTS="$PWD/Resources/mREVIEW.entitlements" DIST="$DIST" "$NOTARIZE" mREVIEW.app
VERSION="$VERSION" UNIVERSAL=1 NO_INSTALL=1 BRIDGE=1 ./build_app.sh
APP_ENTITLEMENTS="$PWD/Resources/mREVIEW.entitlements" DIST="$DIST" "$NOTARIZE" mFRAMES.app
rm -rf mFRAMES.app
(cd "$DIST" && shasum -a 256 mREVIEW.zip > mREVIEW.zip.sha256 && shasum -a 256 mFRAMES.zip > mFRAMES.zip.sha256)
python3 "/Volumes/OWC 6To/TAF/DEV/_TOOLS/release_notes.py" mREVIEW "$VERSION" --sha "$DIST/mREVIEW.zip.sha256" -o "$DIST/notes.md"
gh release create "v$VERSION" "$DIST/mREVIEW.zip" "$DIST/mREVIEW.zip.sha256" "$DIST/mFRAMES.zip" "$DIST/mFRAMES.zip.sha256" --target main --title "mREVIEW $VERSION" --notes-file "$DIST/notes.md"
rm -rf "$DIST"
git fetch -q --tags origin || true          # l'étiquette de la publication numérote ensuite les builds locaux (build_app.sh)
echo "✓ https://github.com/starbudweiser/mREVIEW/releases/tag/v$VERSION"
