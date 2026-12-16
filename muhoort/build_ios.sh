#!/bin/bash
# Muhoort fork: builds the iPhone archives of plugin.notifications.v2:
#   dist/iphone.tgz        the Firebase variant (NotificationsV2Plugin.firebase:
#                          libNotificationsV2Plugin.firebase.a, the Firebase
#                          frameworks from src/ios/EmbeddedFrameworks and
#                          metadata.firebase.lua as metadata.lua), laid out as
#                          upstream's src/ios/build.sh lays out BuiltPlugin/Firebase/iphone.
#                          The app uses this one: it registers with useFCM=true
#                          and the server sends pushes through Firebase; the
#                          plain variant turns useFCM off and gives an Apple
#                          token Firebase refuses.
#   dist/iphone-plain.tgz  the plain variant (libNotificationsV2Plugin.a +
#                          metadata.lua, like upstream's 2023.3693-iphone.tgz)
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

# The libraries: both targets, device (arm64)
cd "$ROOT/src/ios"
for T in NotificationsV2Plugin NotificationsV2Plugin.firebase; do
    xcodebuild -project Plugin.xcodeproj -target "$T" -configuration Release \
        -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
        SYMROOT="$ROOT/build" build | tail -20
done
OUTDIR="$ROOT/build/Release-iphoneos"

# Checks: arm64, the plugin's entry point, and the fix (the two delegate
# methods); the Firebase one also calls FIRMessaging
# (into a variable first: grep -q stops reading early and, with pipefail,
# the producer's broken pipe would fail the check)
check_lib() {
    local LIB="$1"
    [ -f "$LIB" ] || { echo "::error::No $LIB"; exit 1; }
    lipo -info "$LIB"
    local SYMS STRS
    SYMS="$(nm -g "$LIB" 2>/dev/null || true)"
    STRS="$(strings "$LIB")"
    grep -q "_luaopen_plugin_notifications_v2" <<<"$SYMS" || { echo "::error::$LIB: no luaopen_plugin_notifications_v2"; exit 1; }
    for m in "userNotificationCenter:willPresentNotification:withCompletionHandler:" \
             "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:"; do
        grep -qF "$m" <<<"$STRS" || { echo "::error::$LIB lacks $m"; exit 1; }
    done
    echo "ok $LIB"
}
check_lib "$OUTDIR/libNotificationsV2Plugin.a"
check_lib "$OUTDIR/libNotificationsV2Plugin.firebase.a"
FSYMS="$(nm "$OUTDIR/libNotificationsV2Plugin.firebase.a" 2>/dev/null || true)"
grep -q "OBJC_CLASS_\$_FIRMessaging" <<<"$FSYMS" || { echo "::error::The Firebase library doesn't use FIRMessaging"; exit 1; }
# T106: it names FIRAnalytics, so the app's link keeps FirebaseAnalytics
grep -q "OBJC_CLASS_\$_FIRAnalytics" <<<"$FSYMS" || { echo "::error::The Firebase library doesn't name FIRAnalytics"; exit 1; }
echo "ok the Firebase library uses FIRMessaging"

OUT="$ROOT/dist"
rm -rf "$OUT" && mkdir -p "$OUT"

# Plain archive
P="$OUT/plain"
mkdir -p "$P"
cp "$OUTDIR/libNotificationsV2Plugin.a" "$P/"
cp "$ROOT/src/ios/metadata.lua" "$P/metadata.lua"
tar czf "$OUT/iphone-plain.tgz" -C "$P" .

# Firebase archive: the library, metadata.firebase.lua as metadata.lua, and
# each framework of EmbeddedFrameworks (all static: ar archives) next to them
# without Headers/Modules, as upstream's build_plugin_structure copies a
# static framework
F="$OUT/firebase"
mkdir -p "$F"
cp "$OUTDIR/libNotificationsV2Plugin.firebase.a" "$F/"
cp "$ROOT/src/ios/metadata.firebase.lua" "$F/metadata.lua"
for fw in "$ROOT/src/ios/EmbeddedFrameworks"/*.framework; do
    NAME="$(basename "$fw")"
    BIN="$fw/${NAME%.framework}"
    head -c 7 "$BIN" | grep -q '!<arch>' || { echo "::error::$NAME isn't a static framework"; exit 1; }
    rsync -a --exclude Headers --exclude PrivateHeaders --exclude Modules --exclude _CodeSignature \
        --exclude '*.xcconfig' --exclude .DS_Store "$fw" "$F/"
    echo "$NAME: $(lipo -info "$BIN" | sed 's/.*: //')"
done
# Every framework metadata.lua names is in the archive
for name in $(grep -o "frameworks = {[^}]*}" "$F/metadata.lua" | head -1 | grep -oE "'[A-Za-z]+'|\"[A-Za-z]+\"" | tr -d "'\""); do
    [ "$name" = "CoreTelephony" ] && continue   # a system framework
    [ -d "$F/$name.framework" ] || { echo "::error::metadata.lua names $name, not in the archive"; exit 1; }
done
tar czf "$OUT/iphone.tgz" -C "$F" .

tar tzf "$OUT/iphone.tgz" | grep -v "/.*/" | head -40
ls -l "$OUT"/*.tgz
shasum -a 256 "$OUT"/*.tgz
