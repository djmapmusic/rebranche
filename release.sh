#!/bin/bash
# Prépare les fichiers à joindre à une version GitHub (Releases) :
#   dist/Rebranche-<version>.zip  et  dist/Rebranche-<version>.dmg
# L'app est signée « ad hoc » seulement (pas encore notarisée par Apple).
set -e
cd "$(dirname "$0")"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

./test.sh
REBRANCHE_OUT="$WORK" ./build.sh

mkdir -p dist
ZIP="dist/Rebranche-$VERSION.zip"
DMG="dist/Rebranche-$VERSION.dmg"
rm -f "$ZIP" "$DMG"

# Zip qui garde la signature et les attributs de l'app
ditto -c -k --keepParent "$WORK/Rebranche.app" "$WORK/Rebranche.zip"

# Image disque : l'app + un raccourci vers Applications
mkdir "$WORK/dmg"
ditto "$WORK/Rebranche.app" "$WORK/dmg/Rebranche.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname "Rebranché" -srcfolder "$WORK/dmg" -fs HFS+ -format UDZO "$WORK/Rebranche.dmg"

cp -X "$WORK/Rebranche.zip" "$ZIP"
cp -X "$WORK/Rebranche.dmg" "$DMG"

# Liste des versions pour la mise à jour automatique (Sparkle) : appcast.xml, à la racine du dépôt.
# La version est signée avec la clé du trousseau (compte « rebranche », créée par generate_keys).
# Notes de version affichées dans la fenêtre de mise à jour : ReleaseNotes/<version>.html (facultatif).
SPARKLE="${SPARKLE_BIN:-$HOME/Library/Caches/rebranche-tools/sparkle/bin}"
mkdir "$WORK/appcast"
cp "$WORK/Rebranche.zip" "$WORK/appcast/Rebranche-$VERSION.zip"
[ -f appcast.xml ] && cp -X appcast.xml "$WORK/appcast/appcast.xml"
[ -f "ReleaseNotes/$VERSION.html" ] && cp -X "ReleaseNotes/$VERSION.html" "$WORK/appcast/Rebranche-$VERSION.html"
"$SPARKLE/generate_appcast" --account rebranche --embed-release-notes \
  --download-url-prefix "${DOWNLOAD_PREFIX:-https://github.com/djmapmusic/rebranche/releases/download/v$VERSION/}" \
  --link "https://www.map2.net/rebranche.html" \
  "$WORK/appcast"
cp -X "$WORK/appcast/appcast.xml" "${APPCAST_OUT:-appcast.xml}"
echo "✅ Prêt pour GitHub (et appcast.xml mis à jour) :"
ls -lh "$ZIP" "$DMG"
shasum -a 256 "$ZIP" "$DMG"
