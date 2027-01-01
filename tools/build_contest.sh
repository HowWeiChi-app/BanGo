#!/usr/bin/env bash
# 比賽展示版：學校和公告都是虛構的（ios/BanGo/Showcase.swift），畫面裡沒有真實校名和作者名。
# 套件 ID 跟一般版不同，兩個可以同時裝著。
#
# 用法：先自己打開模擬器，再執行  bash tools/build_contest.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcrun simctl list devices booted | grep -q "(Booted)"; then
  echo "沒有開著的模擬器，請先打開一台再執行" >&2
  exit 1
fi
WORK="$PWD/ios/build/contest"
mkdir -p "$WORK"
if ! xcodebuild -project ios/BanGo.xcodeproj -scheme BanGo -configuration Debug \
  -destination "generic/platform=iOS Simulator" -derivedDataPath "$WORK" ARCHS=arm64 \
  PRODUCT_BUNDLE_IDENTIFIER=tw.bango.showcase \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG CONTEST" build > "$WORK/xcodebuild.log" 2>&1; then
  grep "error:" "$WORK/xcodebuild.log" >&2 || tail -30 "$WORK/xcodebuild.log" >&2
  exit 1
fi
xcrun simctl install booted "$WORK/Build/Products/Debug-iphonesimulator/BanGo.app"
xcrun simctl launch booted tw.bango.showcase
