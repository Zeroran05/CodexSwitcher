#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/dist/Codex Switcher.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RES="$CONTENTS/Resources"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "未找到 Swift 编译器。请先执行：xcode-select --install"
  exit 1
fi

[[ "$(uname -m)" == arm64 ]] || { echo "Apple Silicon required"; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
if [[ -n "${CODEX_AUTH_ARCHIVE:-}" ]]; then
  cp "$CODEX_AUTH_ARCHIVE" "$TMP/helper.tgz"
else
  curl -fsSL --proto '=https' --proto-redir '=https' 'https://registry.npmjs.org/@loongphy/codex-auth-darwin-arm64/-/codex-auth-darwin-arm64-0.4.1.tgz' -o "$TMP/helper.tgz"
fi
echo "a37b19e78401d1766ff544a569bf420af8db82feea65852a20557e37de20b51f  $TMP/helper.tgz" | shasum -a 256 -c -
mkdir -p "$CONTENTS/Helpers" "$MACOS" "$RES"
tar -xOf "$TMP/helper.tgz" package/bin/codex-auth > "$TMP/codex-auth"
install -m 755 "$TMP/codex-auth" "$CONTENTS/Helpers/codex-auth"
cp "$ROOT/LICENSE" "$ROOT/LICENSE.codex-auth" "$ROOT/THIRD_PARTY_NOTICES.md" "$RES/"
codesign --force --sign - "$CONTENTS/Helpers/codex-auth"

swift "$ROOT/Tools/Icon.swift" "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$RES/AppIcon.icns"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>CodexSwitcher</string>
  <key>CFBundleIdentifier</key><string>org.codexswitcher.community</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleName</key><string>Codex Switcher</string>
  <key>CFBundleDisplayName</key><string>Codex Switcher</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.1.0</string>
  <key>CFBundleVersion</key><string>211</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Codex Switcher 需要控制 Codex，以便切换账号后重新启动客户端。</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
</dict>
</plist>
PLIST

swiftc -target arm64-apple-macos15.0 -parse-as-library -swift-version 5 -O -framework SwiftUI -framework AppKit \
  "$ROOT/Sources/"*.swift \
  -o "$MACOS/CodexSwitcher"

codesign --force --deep --sign - "$APP"
codesign --verify --strict "$APP"
echo "编译成功：$APP"

