#!/bin/bash
# Lance les tests automatiques de Rebranché.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
python3 Tools/check_translations.py
xcrun swift test --scratch-path "$HOME/Library/Caches/rebranche-build" "$@"
