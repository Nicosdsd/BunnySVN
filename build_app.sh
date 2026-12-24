#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="BunnySVN"
VERSION="1.0.0"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
DMG_PATH="$BUILD_DIR/$APP_NAME-$VERSION.dmg"
DMG_STAGING="$BUILD_DIR/dmg-staging"

echo "Building $APP_NAME $VERSION (release)..."
cd "$ROOT_DIR"

# Try Universal Binary (Apple Silicon + Intel) first; fall back to host arch if needed
if TMPDIR="${TMPDIR:-/tmp}" \
   CLANG_MODULE_CACHE_PATH="/tmp/clang-module-cache" \
   SWIFT_MODULE_CACHE_PATH="/tmp/swift-module-cache" \
   swift build -c release --arch arm64 --arch x86_64 --disable-sandbox 2>/dev/null; then
  BIN_PATH="$ROOT_DIR/.build/apple/Products/Release/$APP_NAME"
  echo "Built Universal Binary (arm64 + x86_64)"
else
  TMPDIR="${TMPDIR:-/tmp}" \
  CLANG_MODULE_CACHE_PATH="/tmp/clang-module-cache" \
  SWIFT_MODULE_CACHE_PATH="/tmp/swift-module-cache" \
  swift build -c release --disable-sandbox
  BIN_PATH="$ROOT_DIR/.build/release/$APP_NAME"
  echo "Built native architecture binary"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>BunnySVN</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.bunnylab.BunnySVN</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>BunnySVN</string>
    <key>CFBundleDisplayName</key>
    <string>BunnySVN</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Folder</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.folder</string>
            </array>
        </dict>
    </array>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>BunnySVN: 查看变更</string>
            </dict>
            <key>NSMessage</key>
            <string>openInBunnySVN</string>
            <key>NSPortName</key>
            <string>BunnySVN</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSFilenamesPboardType</string>
                <string>public.file-url</string>
            </array>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>BunnySVN: Update (更新)</string>
            </dict>
            <key>NSMessage</key>
            <string>svnUpdateFromFinder</string>
            <key>NSPortName</key>
            <string>BunnySVN</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSFilenamesPboardType</string>
                <string>public.file-url</string>
            </array>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>BunnySVN: Commit (提交)</string>
            </dict>
            <key>NSMessage</key>
            <string>svnCommitFromFinder</string>
            <key>NSPortName</key>
            <string>BunnySVN</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSFilenamesPboardType</string>
                <string>public.file-url</string>
            </array>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>BunnySVN: Revert (还原)</string>
            </dict>
            <key>NSMessage</key>
            <string>svnRevertFromFinder</string>
            <key>NSPortName</key>
            <string>BunnySVN</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSFilenamesPboardType</string>
                <string>public.file-url</string>
            </array>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>BunnySVN: 查看日志</string>
            </dict>
            <key>NSMessage</key>
            <string>svnLogFromFinder</string>
            <key>NSPortName</key>
            <string>BunnySVN</string>
            <key>NSSendTypes</key>
            <array>
                <string>NSFilenamesPboardType</string>
                <string>public.file-url</string>
            </array>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

# Ad-hoc sign so macOS local launch runs smoothly
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

# Build compressed .dmg installer
echo "Creating DMG installer..."
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

cat > "$DMG_STAGING/安装与更新说明.txt" << 'EOF'
BunnySVN 安装与更新说明
========================

1. 安装 / 更新：
   将 BunnySVN.app 直接拖入右侧的 Applications 文件夹。
   如果之前安装过，弹窗提示时选择「替换」即可（已添加的仓库与钥匙串密码会自动保留）。

2. 首次打开若提示「无法验证开发者」或「已损坏」：
   打开「终端」执行以下命令解除系统下载隔离属性后重试：
   xattr -cr /Applications/BunnySVN.app

3. 依赖说明：
   需要本机已安装 svn 命令行工具。如未安装，可在终端运行：
   brew install subversion
EOF

hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

rm -rf "$DMG_STAGING"

echo ""
echo "Done!"
echo "  App: $APP_BUNDLE"
echo "  DMG: $DMG_PATH"
