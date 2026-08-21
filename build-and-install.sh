#!/bin/sh
# Build Morning Walk for the iPhone 5s and put it on the device.
#
# Xcode 26 builds these 2021 sources unchanged, but it cannot talk to an
# iOS 12 device at all, so the install goes through libimobiledevice:
#   brew install ideviceinstaller libimobiledevice
#
# The Maps key lives in Config.xcconfig, which git ignores. Copy
# Config.xcconfig.example to Config.xcconfig and put your own key in it.

set -e
cd "$(dirname "$0")"

UDID=${UDID:-da751aa30791fdbafea99357865ecd8ff0607bee}   # the iPhone 5s
# Build outside the repository on purpose. macOS stamps the checkout with a
# com.apple.provenance xattr, it propagates into anything created inside it,
# and codesign then refuses the bundle as "Finder information ... not allowed".
BUILD=${BUILD:-${TMPDIR:-/tmp}/MorningWalk-build}

if [ ! -f Config.xcconfig ]; then
    echo "Config.xcconfig is missing. Copy Config.xcconfig.example to it" >&2
    echo "and fill in your Google Maps key." >&2
    exit 1
fi
KEY=$(sed -n 's/^[[:space:]]*GOOGLE_MAPS_API_KEY[[:space:]]*=[[:space:]]*//p' Config.xcconfig | tr -d '[:space:]')

echo "==> building"
xcodebuild -workspace Explorer.xcworkspace -scheme Explorer \
    -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$BUILD" -allowProvisioningUpdates \
    DEVELOPMENT_TEAM=5PXM46LJJF GOOGLE_MAPS_API_KEY="$KEY" \
    build > "$BUILD.log" 2>&1 || { tail -40 "$BUILD.log"; exit 1; }

APP="$BUILD/Build/Products/Release-iphoneos/Morning Walk.app"
codesign -v --strict "$APP"

echo "==> packaging"
rm -rf "$BUILD/ipa" "$BUILD/MorningWalk.ipa"
mkdir -p "$BUILD/ipa/Payload"
cp -R "$APP" "$BUILD/ipa/Payload/"
( cd "$BUILD/ipa" && zip -qry ../MorningWalk.ipa Payload )

echo "==> installing on $UDID"
ideviceinstaller -u "$UDID" install "$BUILD/MorningWalk.ipa"
