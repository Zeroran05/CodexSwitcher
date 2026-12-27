#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.command
./test.command
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/volume"
ditto --noextattr --norsrc --noacl "dist/Codex Switcher.app" "$tmp/volume/Codex Switcher.app"
ln -s /Applications "$tmp/volume/Applications"
out="dist/CodexSwitcher-2.0.1-beta-arm64.dmg"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "Codex Switcher" -srcfolder "$tmp/volume" "$tmp/app.dmg"
hdiutil verify -quiet "$tmp/app.dmg"
mv "$tmp/app.dmg" "$out"
echo "$out"
