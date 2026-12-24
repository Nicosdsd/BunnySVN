#!/usr/bin/env bash
set -euo pipefail

REPO="Nicosdsd/BunnySVN"
APP_NAME="BunnySVN.app"
ZIP_URL="https://github.com/${REPO}/releases/latest/download/BunnySVN.app.zip"
TMP_DIR="$(mktemp -d /tmp/bunnysvn-install.XXXXXX)"
DEST_APP="/Applications/${APP_NAME}"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "🐰 正在下载最新版 BunnySVN..."
curl -fL --progress-bar "$ZIP_URL" -o "$TMP_DIR/BunnySVN.app.zip"

echo "📦 正在解压并安装到 /Applications..."
ditto -x -k "$TMP_DIR/BunnySVN.app.zip" "$TMP_DIR/extracted"

if [[ ! -d "$TMP_DIR/extracted/$APP_NAME" ]]; then
  echo "❌ 安装包中未找到 $APP_NAME" >&2
  exit 1
fi

# Quit running BunnySVN if open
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

# Register and enable Finder right-click extension
EXT_PATH="$DEST_APP/Contents/PlugIns/BunnySVNFinderSync.appex"
if [[ -d "$EXT_PATH" ]]; then
  echo "🔌 正在启用访达（Finder）一级右键菜单扩展..."
  pluginkit -a "$EXT_PATH" >/dev/null 2>&1 || true
  pluginkit -e use -i com.bunnylab.BunnySVN.FinderSync >/dev/null 2>&1 || true
fi

# Check svn CLI availability
if ! command -v svn >/dev/null 2>&1 && [[ ! -x "/opt/homebrew/bin/svn" ]] && [[ ! -x "/usr/local/bin/svn" ]] && [[ ! -x "$HOME/.local/bin/svn" ]]; then
  echo ""
  echo "⚠️  未检测到 svn 命令行工具，请先运行以下命令安装："
  echo "    brew install subversion"
fi

echo ""
echo "✅ BunnySVN 安装完成！正在启动..."
open "$DEST_APP"
