#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="BunnyTree"
VERSION="1.0.0"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
PLUGINS_DIR="$CONTENTS_DIR/PlugIns"
EXT_NAME="BunnyTreeFinderSync"
EXT_BUNDLE="$PLUGINS_DIR/$EXT_NAME.appex"
EXT_CONTENTS="$EXT_BUNDLE/Contents"
EXT_MACOS="$EXT_CONTENTS/MacOS"
EXT_RESOURCES="$EXT_CONTENTS/Resources"
DMG_PATH="$BUILD_DIR/$APP_NAME-$VERSION.dmg"
ZIP_PATH="$BUILD_DIR/$APP_NAME.app.zip"
DMG_STAGING="$BUILD_DIR/dmg-staging"

echo "Building $APP_NAME $VERSION (release)..."
cd "$ROOT_DIR"

IS_UNIVERSAL=0
if TMPDIR="${TMPDIR:-/tmp}" \
   CLANG_MODULE_CACHE_PATH="/tmp/clang-module-cache" \
   SWIFT_MODULE_CACHE_PATH="/tmp/swift-module-cache" \
   swift build -c release --arch arm64 --arch x86_64 --disable-sandbox 2>/dev/null; then
  BIN_PATH="$ROOT_DIR/.build/apple/Products/Release/$APP_NAME"
  IS_UNIVERSAL=1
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
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$EXT_MACOS" "$EXT_RESOURCES"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

# Build Finder Sync Extension (.appex)
echo "Building Finder Sync Extension ($EXT_NAME.appex)..."
SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"
EXT_SRC="$ROOT_DIR/Sources/FinderSyncExtension/FinderSync.swift"
EXT_ENTITLEMENTS="$ROOT_DIR/Sources/FinderSyncExtension/FinderSync.entitlements"

if [[ "$IS_UNIVERSAL" -eq 1 ]]; then
  swiftc -O -parse-as-library -application-extension \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -module-name "$EXT_NAME" \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$EXT_SRC" -o "/tmp/${EXT_NAME}_arm64"

  swiftc -O -parse-as-library -application-extension \
    -target x86_64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -module-name "$EXT_NAME" \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$EXT_SRC" -o "/tmp/${EXT_NAME}_x86_64"

  lipo -create "/tmp/${EXT_NAME}_arm64" "/tmp/${EXT_NAME}_x86_64" -output "$EXT_MACOS/$EXT_NAME"
  rm -f "/tmp/${EXT_NAME}_arm64" "/tmp/${EXT_NAME}_x86_64"
else
  swiftc -O -parse-as-library -application-extension \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -module-name "$EXT_NAME" \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$EXT_SRC" -o "$EXT_MACOS/$EXT_NAME"
fi
chmod +x "$EXT_MACOS/$EXT_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIconSource.png" ]]; then
  cp "$ROOT_DIR/Resources/AppIconSource.png" "$EXT_RESOURCES/MenuIcon.png"
fi

cat > "$EXT_CONTENTS/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>BunnyTree Finder 扩展</string>
    <key>CFBundleExecutable</key>
    <string>${EXT_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.bunnylab.BunnyTree.FinderSync</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${EXT_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionAttributes</key>
        <dict>
            <key>NSExtensionPointName</key>
            <string>com.apple.FinderSync</string>
        </dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.FinderSync</string>
        <key>NSExtensionPrincipalClass</key>
        <string>FinderSync</string>
    </dict>
</dict>
</plist>
EOF

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>BunnyTree</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.bunnylab.BunnyTree</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>BunnyTree</string>
    <key>CFBundleDisplayName</key>
    <string>BunnyTree</string>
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
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.bunnylab.BunnyTree</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>bunnytree</string>
                <string>bunnysvn</string>
            </array>
        </dict>
    </array>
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
</dict>
</plist>
EOF

# Sign extension first with App Sandbox entitlement (required for FinderSync), then outer app
codesign --force --sign - --entitlements "$EXT_ENTITLEMENTS" "$EXT_BUNDLE"
codesign --force --sign - "$APP_BUNDLE"

# Build zip archive for one-line installer
echo "Creating ZIP archive..."
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# Build compressed .dmg installer
echo "Creating DMG installer..."
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

cat > "$DMG_STAGING/点我一键安装.command" << 'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_APP="$SCRIPT_DIR/BunnyTree.app"
DEST_APP="/Applications/BunnyTree.app"

echo "🐰 正在安装 / 更新 BunnyTree 到 /Applications..."
osascript -e 'tell application "BunnyTree" to quit' >/dev/null 2>&1 || true
osascript -e 'tell application "BunnySVN" to quit' >/dev/null 2>&1 || true
sleep 0.5

if [[ -w "/Applications" ]]; then
  rm -rf "$DEST_APP"
  ditto "$SRC_APP" "$DEST_APP"
else
  echo "🔐 请输入本机开机密码以写入 /Applications："
  sudo rm -rf "$DEST_APP"
  sudo ditto "$SRC_APP" "$DEST_APP"
fi

# 停用旧版 BunnySVN 扩展，启用 BunnyTree Finder 一级右键扩展
pluginkit -e ignore -i com.bunnylab.BunnySVN.FinderSync >/dev/null 2>&1 || true
EXT_PATH="$DEST_APP/Contents/PlugIns/BunnyTreeFinderSync.appex"
if [[ -d "$EXT_PATH" ]]; then
  echo "🔌 正在启用访达（Finder）一级右键菜单..."
  pluginkit -a "$EXT_PATH" >/dev/null 2>&1 || true
  pluginkit -e use -i com.bunnylab.BunnyTree.FinderSync >/dev/null 2>&1 || true
fi

echo ""
echo "✅ BunnyTree 安装完成！正在启动..."
open "$DEST_APP"
EOF
chmod +x "$DMG_STAGING/点我一键安装.command"

cat > "$DMG_STAGING/安装与更新说明.txt" << 'EOF'
BunnyTree 安装与更新说明
========================

推荐一键命令行安装（无系统拦截弹窗）：
  curl -fsSL https://github.com/Nicosdsd/BunnyTree/releases/latest/download/install.sh | bash

或使用本 DMG：
  将 BunnyTree.app 拖入 Applications 文件夹即可。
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
echo "  ZIP: $ZIP_PATH"
echo "  DMG: $DMG_PATH"
