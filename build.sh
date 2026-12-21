#!/bin/bash
# Compile « Rebranche.app » (affichée « Rebranché ») et l'installe dans ~/Applications.
# Le code source reste ici (disque externe). La compilation se fait dans un dossier
# temporaire du Mac, car le disque externe est en exFAT (incompatible avec la signature d'app).
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/Rebranche.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Les fichiers intermédiaires vont dans les caches du Mac (pas sur le disque exFAT).
SCRATCH="$HOME/Library/Caches/rebranche-build"
xcrun swift build -c release --arch arm64 --arch x86_64 --scratch-path "$SCRATCH"
BIN="$(xcrun swift build -c release --arch arm64 --arch x86_64 --scratch-path "$SCRATCH" --show-bin-path)"
cp "$BIN/Rebranche" "$APP/Contents/MacOS/Rebranche"
# Sparkle (mise à jour automatique) va dans Contents/Frameworks
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp -X Info.plist "$APP/Contents/Info.plist"
# Traductions : vérifie qu'il n'en manque aucune, puis génère et copie les fichiers .strings.
python3 Tools/check_translations.py
python3 Tools/translations.py
for l in Resources/*.lproj; do
  mkdir -p "$APP/Contents/$l"
  for f in "$l"/*.strings; do
    case "$(basename "$f")" in ._*) continue ;; esac
    cp -X "$f" "$APP/Contents/$l/"
  done
done
xcrun swift Tools/MakeIcon.swift "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp -X LICENSE "$APP/Contents/Resources/LICENSE"
xattr -cr "$APP"
# Signature ad hoc : d'abord les morceaux de Sparkle, puis l'app
codesign --force --deep --sign - "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$APP"

# Mode publication : release.sh demande l'app dans un dossier, sans l'installer.
if [ -n "$REBRANCHE_OUT" ]; then
  rm -rf "$REBRANCHE_OUT/Rebranche.app"; ditto "$APP" "$REBRANCHE_OUT/Rebranche.app"
  echo "✅ Compilée : $REBRANCHE_OUT/Rebranche.app"; exit 0
fi

DEST="$HOME/Applications/Rebranche.app"
mkdir -p "$HOME/Applications"
pkill -x Rebranche 2>/dev/null || true
sleep 1
rm -rf "$DEST"
ditto "$APP" "$DEST"
echo "✅ Installée : $DEST"
