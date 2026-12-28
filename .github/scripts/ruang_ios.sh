#!/usr/bin/env bash
# Run from the repository root in a disposable macOS checkout.
set -euo pipefail
: "${RUANG_GIT_SHA:?}" "${RUANG_BUILD_NUM:?}"

# Rust otherwise links for iOS 10, which lacks symbols used by the iOS 15 codecs.
export IPHONEOS_DEPLOYMENT_TARGET=15.0
rustc --target aarch64-apple-ios --print deployment-target | grep -Fx 'IPHONEOS_DEPLOYMENT_TARGET=15.0'
cargo build --locked --features flutter,hwcodec --release --target aarch64-apple-ios --lib
core=target/aarch64-apple-ios/release/liblibrustdesk.a
lipo "$core" -verify_arch arm64

cd flutter
for icon in ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png; do
  pixels=$(sips -g pixelWidth "$icon" | awk '/pixelWidth:/ {print $2}')
  sips -z "$pixels" "$pixels" ios/Ruang.png --out "$icon"
done

# Set the identity before Xcode compiles the app. No previous IPA is an input.
sed -i '' 's/PRODUCT_BUNDLE_IDENTIFIER = com.carriez.flutterHbb;/PRODUCT_BUNDLE_IDENTIFIER = id.patternalcreation.ruang;/g' ios/Runner.xcodeproj/project.pbxproj
plist=ios/Runner/Info.plist
plutil -replace CFBundleDisplayName -string Ruang "$plist"
plutil -insert RUANG_GIT_SHA -string "$RUANG_GIT_SHA" "$plist"
plutil -insert RUANG_BUILD_NUM -string "$RUANG_BUILD_NUM" "$plist"
flutter build ios --release --no-codesign --no-pub --build-number="$RUANG_BUILD_NUM" --dart-define="RUANG_BUILD_NUM=$RUANG_BUILD_NUM"
git diff --exit-code -- pubspec.lock
# CocoaPods may update its own version and local plugin checksums.
# Require the resolved pod names, versions and dependencies to stay pinned.
diff -u <(git show HEAD:flutter/ios/Podfile.lock | sed '/^DEPENDENCIES:/,$d') \
        <(sed '/^DEPENDENCIES:/,$d' ios/Podfile.lock)

app=build/ios/iphoneos/Runner.app
for file in Runner Frameworks/App.framework/App Frameworks/Flutter.framework/Flutter; do
  lipo "$app/$file" -verify_arch arm64
done
otool -ov "$app/Runner" > build/ios/objc.txt
grep -F 'RuangClipboard' build/ios/objc.txt > /dev/null
grep -F 'readPng:' build/ios/objc.txt > /dev/null
grep -F 'copyLocalText:' build/ios/objc.txt > /dev/null
mkdir Payload
ditto "$app" Payload/Runner.app
ditto -c -k --norsrc --keepParent Payload "Ruang-iPad-$RUANG_BUILD_NUM-unsigned.ipa"
