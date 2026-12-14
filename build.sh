#!/bin/bash
# Compila MusicWidget en release y lo empaqueta como build/MusicWidget.app
#
#   ./build.sh            compila y empaqueta
#   ./build.sh install    además lo copia a /Applications y lo abre
set -euo pipefail
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Faltan las Command Line Tools. Instálalas con: xcode-select --install" >&2
    exit 1
fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/MusicWidget"

BIN_DIR="$(dirname "$BIN")"

APP="build/MusicWidget.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/MusicWidget"
cp "$BIN_DIR/libNowPlayingAdapter.dylib" "$APP/Contents/Frameworks/"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Firma local: suficiente para usarlo en este Mac y para el permiso de Automatización.
codesign --force --sign - "$APP/Contents/Frameworks/libNowPlayingAdapter.dylib"
codesign --force --sign - "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Support/Info.plist)"
echo "MusicWidget $VERSION → $APP"

if [[ "${1:-}" == "install" ]]; then
    DEST="/Applications/MusicWidget.app"
    pkill -x MusicWidget 2>/dev/null || true
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Instalado en $DEST"
fi
