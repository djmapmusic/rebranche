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
echo "✅ Prêt pour GitHub :"
ls -lh "$ZIP" "$DMG"
shasum -a 256 "$ZIP" "$DMG"
