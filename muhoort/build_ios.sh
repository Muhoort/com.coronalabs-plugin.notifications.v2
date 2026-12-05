#!/bin/bash
# Muhoort fork: builds dist/iphone.tgz, the iPhone archive of
# plugin.notifications.v2 (libNotificationsV2Plugin.a + metadata.lua, the
# plain variant without Firebase, like upstream's 2023.3693-iphone.tgz).
# Needs a Mac with Xcode and SOLAR2D_BUILD (e.g. 2026.3736): the Xcode
# project takes Solar2D's headers from
# ~/Library/Application Support/Corona/Native (src/ios/CoronaNative.xcconfig),
# which this script fills from the Solar2D macOS download.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${SOLAR2D_BUILD:?set SOLAR2D_BUILD, e.g. 2026.3736}"
NUM="${SOLAR2D_BUILD#*.}"
TMP="${RUNNER_TEMP:-$(mktemp -d)}"
echo "$(xcodebuild -version | head -1), iOS SDK $(xcrun --sdk iphoneos --show-sdk-version)"

# Solar2D's Native folder (headers + libraries for plugins)
NATIVE="$HOME/Library/Application Support/Corona/Native"
if [ ! -d "$NATIVE/Corona/ios/include" ]; then
    DMG="$TMP/Solar2D-$SOLAR2D_BUILD.dmg"
    curl -fsSL --retry 3 -o "$DMG" \
        "https://github.com/coronalabs/corona/releases/download/$NUM/Solar2D-macOS-$SOLAR2D_BUILD.dmg"
    MNT="$TMP/solar2d"
    hdiutil attach "$DMG" -nobrowse -noautoopen -readonly -mountpoint "$MNT" >/dev/null
    trap 'hdiutil detach "$MNT" -force >/dev/null 2>&1 || true' EXIT
    SRC="$(find "$MNT" -maxdepth 3 -type d -path '*/Native/Corona' | head -1)"
    [ -n "$SRC" ] || { echo "::error::No Native/Corona in the Solar2D download"; find "$MNT" -maxdepth 2; exit 1; }
    mkdir -p "$NATIVE"
    cp -R "$SRC" "$NATIVE/"
fi
ls "$NATIVE/Corona/ios/include/Corona" | head -5

# The library: the plain target, device (arm64)
cd "$ROOT/src/ios"
xcodebuild -project Plugin.xcodeproj -target NotificationsV2Plugin -configuration Release \
    -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
    SYMROOT="$ROOT/build" build | tail -20
LIB="$ROOT/build/Release-iphoneos/libNotificationsV2Plugin.a"
[ -f "$LIB" ] || { echo "::error::No $LIB"; exit 1; }

# Checks: arm64, the plugin's entry point, and the fix (the two delegate methods)
lipo -info "$LIB"
# (into a variable first: grep -q stops reading early and, with pipefail,
# the producer's broken pipe would fail the check)
SYMS="$(nm -g "$LIB" 2>/dev/null || true)"
STRS="$(strings "$LIB")"
grep -q "_luaopen_plugin_notifications_v2" <<<"$SYMS" || { echo "::error::No luaopen_plugin_notifications_v2"; exit 1; }
for m in "userNotificationCenter:willPresentNotification:withCompletionHandler:" \
         "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:"; do
    grep -qF "$m" <<<"$STRS" || { echo "::error::The library lacks $m"; exit 1; }
    echo "has $m"
done

# The archive, laid out as upstream's
OUT="$ROOT/dist"
rm -rf "$OUT" && mkdir -p "$OUT/iphone"
cp "$LIB" "$OUT/iphone/"
cp "$ROOT/src/ios/metadata.lua" "$OUT/iphone/metadata.lua"
tar czf "$OUT/iphone.tgz" -C "$OUT/iphone" libNotificationsV2Plugin.a metadata.lua
tar tzvf "$OUT/iphone.tgz"
shasum -a 256 "$OUT/iphone.tgz"
