#!/usr/bin/env bash
set -euo pipefail

REPO="Nicosdsd/BunnyTree"
APP_NAME="BunnyTree.app"
ZIP_URL="https://github.com/${REPO}/releases/latest/download/BunnyTree.app.zip"
TMP_DIR="$(mktemp -d /tmp/bunnytree-install.XXXXXX)"
DEST_APP="/Applications/${APP_NAME}"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "🐰 正在下载最新版 BunnyTree..."
curl -fL --progress-bar "$ZIP_URL" -o "$TMP_DIR/BunnyTree.app.zip"

echo "📦 正在解压并安装到 /Applications..."
ditto -x -k "$TMP_DIR/BunnyTree.app.zip" "$TMP_DIR/extracted"

if [[ ! -d "$TMP_DIR/extracted/$APP_NAME" ]]; then
  echo "❌ 安装包中未找到 $APP_NAME" >&2
  exit 1
fi

# Quit running instances (including legacy BunnySVN if present)
osascript -e 'tell application "BunnyTree" to quit' >/dev/null 2>&1 || true
osascript -e 'tell application "BunnySVN" to quit' >/dev/null 2>&1 || true
sleep 0.5

if [[ -w "/Applications" ]]; then
  rm -rf "$DEST_APP"
  ditto "$TMP_DIR/extracted/$APP_NAME" "$DEST_APP"
else
  echo "🔐 需要管理员权限写入 /Applications："
  sudo rm -rf "$DEST_APP"
  sudo ditto "$TMP_DIR/extracted/$APP_NAME" "$DEST_APP"
fi

# Disable legacy BunnySVN Finder extension if present, enable BunnyTree extension
pluginkit -e ignore -i com.bunnylab.BunnySVN.FinderSync >/dev/null 2>&1 || true
EXT_PATH="$DEST_APP/Contents/PlugIns/BunnyTreeFinderSync.appex"
if [[ -d "$EXT_PATH" ]]; then
  echo "🔌 正在启用访达（Finder）一级右键菜单扩展..."
  pluginkit -a "$EXT_PATH" >/dev/null 2>&1 || true
  pluginkit -e use -i com.bunnylab.BunnyTree.FinderSync >/dev/null 2>&1 || true
fi

if ! command -v svn >/dev/null 2>&1 && [[ ! -x "/opt/homebrew/bin/svn" ]] && [[ ! -x "/usr/local/bin/svn" ]] && [[ ! -x "$HOME/.local/bin/svn" ]]; then
  echo ""
  echo "ℹ️  提示：如需管理 SVN 仓库，可运行 brew install subversion 安装 svn 命令行工具"
fi

echo ""
echo "✅ BunnyTree 安装完成！正在启动..."
open "$DEST_APP"
