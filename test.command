#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc Sources/Quota.swift Sources/AccountChange.swift Sources/AccountList.swift Sources/Schedule.swift Tests/main.swift -o "$tmp/check"
"$tmp/check"
helper="$PWD/dist/Codex Switcher.app/Contents/Helpers/codex-auth"
mkdir "$tmp/empty"
env -i HOME="$tmp/empty" PATH=/usr/bin:/bin "$helper" --version | grep -Fx 'codex-auth 0.4.1'
env -i HOME="$tmp/empty" PATH=/usr/bin:/bin "$helper" list --skip-api | awk '/ACCOUNT/ {found=1} END {exit !(found && NR==1)}'
echo 'PASS isolated empty account list'
app="$PWD/dist/Codex Switcher.app"
codesign --verify --deep --strict "$app"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
for binary in "$helper" "$app/Contents/MacOS/CodexSwitcher"; do
  required="$(otool -l "$binary" | awk '$1=="minos" {print $2}')"
  [[ "$required" == "$minimum" ]] || { echo "Unexpected deployment target: $required"; exit 1; }
done
echo "PASS signature and macOS $minimum deployment targets"
iconutil -c iconset "$app/Contents/Resources/AppIcon.icns" -o "$tmp/check.iconset"
test -s "$tmp/check.iconset/icon_512x512@2x.png"
echo "PASS app icon"
