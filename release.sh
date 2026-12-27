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

# Le Finder repère le disque par son nom : un autre disque « Rebranché » déjà ouvert le tromperait.
if [ -d "/Volumes/Rebranché" ]; then
  echo "❌ Un disque « Rebranché » est déjà ouvert (un ancien .dmg ?). Éjecte-le, puis relance."; exit 1
fi
# Lien « Aide · Help » du .dmg : guide pas à pas du premier lancement. La page doit exister avant de publier.
HELP_URL="${HELP_URL:-https://www.map2.net/rebranche-aide.html}"
curl -sfIL -o /dev/null "$HELP_URL" || { echo "❌ Page d'aide introuvable : $HELP_URL (à mettre en ligne d'abord)"; exit 1; }
HELP_NAME="Aide · Help"

# Image disque soignée : fond « glisse dans Applications », icônes placées, lien d'aide, icône orange sur le disque.
mkdir -p "$WORK/dmg/.background"
ditto "$WORK/Rebranche.app" "$WORK/dmg/Rebranche.app"
ln -s /Applications "$WORK/dmg/Applications"
cat > "$WORK/dmg/$HELP_NAME.webloc" <<WEBLOC
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>URL</key><string>$HELP_URL</string></dict></plist>
WEBLOC
xcrun swift Tools/DMGBackground.swift "$WORK/fond"
xcrun swift Tools/SetIcon.swift "$WORK/fond/aide.png" "$WORK/dmg/$HELP_NAME.webloc" || { echo "❌ Icône du lien d'aide"; exit 1; }
SetFile -a E "$WORK/dmg/$HELP_NAME.webloc"
tiffutil -cathidpicheck "$WORK/fond/fond.png" "$WORK/fond/fond@2x.png" -out "$WORK/dmg/.background/fond.tiff" >/dev/null
hdiutil create -quiet -volname "Rebranché" -srcfolder "$WORK/dmg" -fs HFS+ -format UDRW "$WORK/rw.dmg"
MP="$(hdiutil attach -readwrite -noverify -noautoopen "$WORK/rw.dmg" | awk -F '\t' '/Apple_HFS/ {print $NF}')"
[ -d "$MP" ] || { echo "❌ Image disque non montée"; exit 1; }
osascript - "$MP" "$HELP_NAME.webloc" <<'APPLESCRIPT'
on run argv
  set mp to item 1 of argv
  set aide to item 2 of argv
  tell application "Finder"
    set d to (POSIX file mp as alias)
    open d
    set w to container window of d
    set current view of w to icon view
    try
      set toolbar visible of w to false
    end try
    try
      set statusbar visible of w to false
    end try
    set bounds of w to {200, 120, 840, 548}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 96
    set text size of o to 13
    set bg to (POSIX file (mp & "/.background/fond.tiff") as alias)
    set background picture of o to bg
    set position of item "Rebranche.app" of d to {170, 172}
    set position of item "Applications" of d to {470, 172}
    set position of item aide of d to {540, 300}
    update d without registering applications
    delay 2
    close w
  end tell
end run
APPLESCRIPT
# Icône orange du disque. Posée après le Finder, qui l'efface quand il range la fenêtre.
cp "$WORK/Rebranche.app/Contents/Resources/AppIcon.icns" "$MP/.VolumeIcon.icns"
SetFile -a V "$MP/.VolumeIcon.icns"
SetFile -a C "$MP"
sync
hdiutil detach -quiet "$MP" || { sleep 3; hdiutil detach -force -quiet "$MP"; }
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$WORK/Rebranche.dmg"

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
