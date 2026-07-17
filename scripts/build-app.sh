#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/mininotas-native-clang-cache"
export SWIFT_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/mininotas-native-swift-cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$SWIFT_MODULE_CACHE_PATH"

swift build --disable-sandbox -c release -Xswiftc -disable-batch-mode

APP="$ROOT/dist/MiniNotas.app"
rm -rf "$ROOT/dist/MiniNotas-Native.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/MiniNotasNative" "$APP/Contents/MacOS/MiniNotasNative"
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
cp -R "$ROOT/Packaging/Resources/." "$APP/Contents/Resources/"

codesign --force --deep --sign - "$APP"
echo "$APP"
