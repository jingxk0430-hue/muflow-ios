#!/usr/bin/env bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_repo="$(cd "$task_root/../.." && pwd)"
task_output="$task_root/build/mac-tests"
task_target="$(uname -m)-apple-macosx15.0"
mkdir -p "$task_output"
# test-online.sh builds the shared parser object immediately before this step.
xcrun swiftc -target "$task_target" -swift-version 5 -parse-as-library -I "$task_output" "$task_output/DanmakuCore.o" \
  "$task_root/Source/BilibiliSource.swift" "$task_root/Source/OnlineSourceBridge.swift" "$task_root/Source/SiteHTTP.swift" "$task_root/Source/AutoMatch.swift" \
  "$task_repo/App/Services/DanmakuService.swift" "$task_repo/App/Services/DanmakuSourceLink.swift" \
  "$task_repo/App/Services/NativeDanmakuService.swift" "$task_repo/App/Services/YoukuDanmakuService.swift" \
  "$task_root/Tests/AutoMatchLiveTests.swift" -lz -o "$task_output/auto-match-live-tests"
"$task_output/auto-match-live-tests" "$task_root/build/auto-match-live-result.json"
