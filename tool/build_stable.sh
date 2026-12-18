#!/usr/bin/env bash
# Run in an isolated source export with the approved version in pubspec.yaml.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(sed -n 's/^version: //p' pubspec.yaml)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[1-9][0-9]*$ ]] || { echo 'Invalid stable version' >&2; exit 1; }
flags=(--release --dart-define=APP_ENV=stable --dart-define=APP_BETA=false)
case "$1" in
  android)
    flutter build apk "${flags[@]}" --split-per-abi
    python3 tool/verify_build_channel.py stable build/app/outputs/flutter-apk/app-{arm64-v8a,armeabi-v7a,x86_64}-release.apk
    ;;
  macos)
    flutter build macos "${flags[@]}"
    app=build/macos/Build/Products/Release/BfClash.app
    python3 tool/verify_build_channel.py stable "$app/Contents/Frameworks/App.framework/Versions/A/App"
    plist="$app/Contents/Info.plist"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" == com.bfclash.client ]]
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$plist")" == "https://raw.githubusercontent.com/bft2249228496/BfClash/main/updates/macos/stable.xml" ]]
    ;;
  *) echo 'Expected android or macos' >&2; exit 2 ;;
esac
