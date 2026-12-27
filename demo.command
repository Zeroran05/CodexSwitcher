#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.command
./test.command
open -n "$PWD/dist/Codex Switcher.app" --args --demo --show-schedule
