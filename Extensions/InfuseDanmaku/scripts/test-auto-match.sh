#!/usr/bin/env bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_output="$task_root/build/mac-tests"
mkdir -p "$task_output"
xcrun swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -parse-as-library \
  "$task_root/Source/AutoMatch.swift" "$task_root/Source/SiteHTTP.swift" \
  "$task_root/Tests/AutoMatchTests.swift" "$task_root/Tests/TencentAutoMatchTests.swift" -o "$task_output/auto-match-tests"
IFD_TEST_RESULT="$task_root/build/auto-match-result.json" IFD_LIVE_SEARCH_FIXTURE="$task_root/Tests/Fixtures/auto-search-yirenzhixia-live.json" "$task_output/auto-match-tests"
