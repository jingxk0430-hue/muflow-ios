#!/usr/bin/env bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_output="$task_root/build/mac-tests"
mkdir -p "$task_output"
xcrun swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -parse-as-library \
  "$task_root/Source/AutoMatch.swift" "$task_root/Source/SiteHTTP.swift" \
  "$task_root/Tests/AutoMatchTests.swift" -o "$task_output/auto-match-tests"
"$task_output/auto-match-tests"
