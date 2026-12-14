#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" Sources/Luma/{Library,Services,Store,Reminders,Planner}.swift Tests/LumaTests/Checks.swift -o .local/checks
.local/checks
if [[ ${1:-} = "--app" ]]; then
    Scripts/build.sh debug
    .local/Luma.app/Contents/MacOS/Luma --snapshot
fi
