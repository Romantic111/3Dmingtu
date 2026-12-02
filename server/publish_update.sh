#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-}"
NOTES="${2:-常规更新与优化}"
INCLUDE_ASSETS="${3:-}"
APP_DIR="/opt/yixue-mingtu"
GODOT_BIN="/usr/local/bin/godot"

if [ -z "$VERSION" ]; then
  echo "用法: sudo bash server/publish_update.sh <版本号> [更新说明] [--include-assets]"
  echo "示例: sudo bash server/publish_update.sh 0.1.4 \"优化AI与平衡性调整\""
  exit 1
fi

echo "=== [1/3] 拉取最新代码 ==="
git -C "$APP_DIR" pull --ff-only

echo "=== [2/3] 生成热更新补丁包 v${VERSION} ==="
EXTRA_FLAG=""
if [ "$INCLUDE_ASSETS" = "--include-assets" ]; then
  EXTRA_FLAG="--include-assets"
fi
"$GODOT_BIN" --headless --path "$APP_DIR" --script res://server/build_patch.gd -- "--version=${VERSION}" "--notes=${NOTES}" $EXTRA_FLAG

echo "=== [3/3] 重启游戏服务端 ==="
systemctl restart yixue-server
sleep 2
systemctl status yixue-server --no-pager

echo ""
echo "热更新 v${VERSION} 发布完成！所有客户端下次打开游戏将自动检测并提示更新。"
