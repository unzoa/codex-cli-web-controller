#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Codex CLI Web Controller.app"

"$ROOT/scripts/build-app.sh"

mkdir -p "$DEST_DIR"
pkill -x CodexWebController 2>/dev/null || true
sleep 1
ditto "$ROOT/build/Codex CLI Web Controller.app" "$DEST"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$DEST" >/dev/null 2>&1 || true

echo "Installed: $DEST"
echo "可以把 App 从 ~/Applications 拖到 Dock，之后双击即可启动。"
open "$DEST"
