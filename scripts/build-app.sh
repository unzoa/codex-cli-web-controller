#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Codex CLI Web Controller"
EXECUTABLE="CodexWebController"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
ICONSET="$BUILD_DIR/AppIcon.iconset"
ICON_SOURCE="$ROOT/Resources/AppIcon.png"
ROUNDED_ICON="$BUILD_DIR/AppIcon-rounded.png"

cd "$ROOT"

swift build -c release --product "$EXECUTABLE"
BIN_PATH="$(swift build -c release --show-bin-path)/$EXECUTABLE"

# 生成 macOS 圆角图标；缺少 Pillow 时回退到原始方形图标，避免构建直接失败。
if python3 -c "import PIL" >/dev/null 2>&1; then
    python3 "$ROOT/scripts/round-icon.py" "$ICON_SOURCE" "$ROUNDED_ICON"
    ICON_SOURCE="$ROUNDED_ICON"
else
    echo "Warning: Pillow not installed; using square icon." >&2
fi

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ICONSET"
cp "$BIN_PATH" "$MACOS_DIR/$EXECUTABLE"
chmod +x "$MACOS_DIR/$EXECUTABLE"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ICON_SOURCE" "$RESOURCES_DIR/AppIcon.png"

for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "$RESOURCES_DIR/AppIcon.icns"
codesign --force --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
touch "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
