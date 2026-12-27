#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc Sources/Schedule.swift Tests/main.swift -o "$tmp/check"
"$tmp/check"
helper="$PWD/dist/Codex Switcher.app/Contents/Helpers/codex-auth"
mkdir "$tmp/empty"
env -i HOME="$tmp/empty" PATH=/usr/bin:/bin "$helper" --version | grep -Fx 'codex-auth 0.4.1'
env -i HOME="$tmp/empty" PATH=/usr/bin:/bin "$helper" list --skip-api | awk '/ACCOUNT/ {found=1} END {exit !(found && NR==1)}'
echo 'PASS isolated empty account list'
