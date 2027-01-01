#!/usr/bin/env bash
# 編譯要發布的 iPhone 和 Android 版，放到 dist/release/。
# Android 只包 arm64（64 位元 ARM），APK 約 25MB，放得進下載頁的私人空間（單檔上限 50MB）。
# iPhone 版沒有簽名，安裝時用 Sideloadly 或 AltStore 以自己的 Apple ID 簽。
#
# 用法：在 repo 根目錄執行  bash tools/build_release.sh

set -euo pipefail
cd "$(dirname "$0")/.."

project=(ios/*.xcodeproj)
APP="$(basename "${project[0]}" .xcodeproj)"
VERSION="$(sed -n 's/^version: \([^+]*\).*/\1/p' app/pubspec.yaml)"
IOS_VERSION="$(sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p' "${project[0]}/project.pbxproj" | head -1)"
if [ "$VERSION" != "$IOS_VERSION" ]; then
  echo "版本不一致：Android $VERSION，iPhone $IOS_VERSION" >&2
  exit 1
fi

OUT="$PWD/dist/release"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"

echo "== Android $VERSION"
(
  cd app
  # android/ 是產生的檔案；舊的留著會沿用過去的套件 ID 和名稱
  rm -rf android
  bash tool/prepare_android.sh
  flutter pub get
  flutter analyze --no-fatal-infos
  flutter test
  # force-version-code-ignoring-abi：版本號維持 pubspec 寫的數字，裝過舊通用版的手機才能直接更新
  flutter build apk --release --split-per-abi --target-platform android-arm64 -P force-version-code-ignoring-abi=true
)
cp app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$OUT/$APP-$VERSION.apk"

echo "== iPhone $VERSION"
if ! xcodebuild -project "${project[0]}" -target "$APP" -configuration Release -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO SYMROOT="$WORK/products" OBJROOT="$WORK/objects" build > "$WORK/xcodebuild.log" 2>&1; then
  tail -30 "$WORK/xcodebuild.log" >&2
  exit 1
fi
mkdir "$WORK/Payload"
cp -R "$WORK/products/Release-iphoneos/$APP.app" "$WORK/Payload/"
(cd "$WORK" && zip -qry "$OUT/$APP-$VERSION.ipa" Payload)

echo "== 完成"
(cd "$OUT" && shasum -a 256 ./*)
