#!/bin/sh
# Build Morning Walk (PQR.Explorer) for the iPhone 5s (iOS 12.5.8) with Xcode 27 or later, and install it.
# With Xcode 26, build-and-install.sh does the same through Xcode's own signing.
#
# Xcode 27's iOS SDK refuses IPHONEOS_DEPLOYMENT_TARGET below 15.0, so this tells the build
# system 15.0 and the compiler and linker 12.0, then rebuilds for 12.0 the parts the build
# system still made for 15 (storyboards, asset catalog, the CocoaPods stub framework).
# It builds unsigned and signs with a valid local profile that matches the bundle id and lists
# the phone - an explicit one if there is one, else the team's wildcard profile.
#
#   NO_INSTALL=1 ./build-and-install-xcode27.sh     build and sign only
#   UDID=... ./build-and-install-xcode27.sh         another device

set -e
cd "$(dirname "$0")"

UDID=${UDID:-da751aa30791fdbafea99357865ecd8ff0607bee}   # the iPhone 5s
TEAM=5PXM46LJJF
BUNDLE=PQR.Explorer
NAME="Morning Walk"
MIN=12.0
# Outside the project folder: macOS's provenance attribute there makes codesign refuse the bundle.
BUILD=${BUILD:-${TMPDIR:-/tmp}/MorningWalk-build27}

if [ ! -f Config.xcconfig ]; then
    echo "Config.xcconfig is missing. Copy Config.xcconfig.example to it" >&2
    echo "and fill in your Google Maps key." >&2
    exit 1
fi
KEY=$(sed -n 's/^[[:space:]]*GOOGLE_MAPS_API_KEY[[:space:]]*=[[:space:]]*//p' Config.xcconfig | tr -d '[:space:]')

echo "==> building (Xcode $(xcodebuild -version | head -1 | cut -d' ' -f2), compiling for iOS $MIN)"
rm -rf "$BUILD"
mkdir -p "$BUILD"
xcodebuild -workspace Explorer.xcworkspace -scheme Explorer \
    -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$BUILD/dd" CODE_SIGNING_ALLOWED=NO \
    GOOGLE_MAPS_API_KEY="$KEY" IPHONEOS_DEPLOYMENT_TARGET=15.0 \
    LLVM_TARGET_TRIPLE_OS_VERSION=ios$MIN SWIFT_DEPLOYMENT_TARGET=$MIN \
    build > "$BUILD/build.log" 2>&1 || { tail -40 "$BUILD/build.log"; exit 1; }

APP="$BUILD/dd/Build/Products/Release-iphoneos/$NAME.app"
STUB="$APP/Frameworks/Pods_Explorer.framework/Pods_Explorer"

echo "==> rebuilding storyboards, assets and the stub framework for iOS $MIN"
for SB in Explorer/Base.lproj/*.storyboard; do
    SBN=$(basename "$SB" .storyboard)
    rm -rf "$APP/Base.lproj/$SBN.storyboardc"
    xcrun ibtool --errors --module Morning_Walk --target-device iphone \
        --minimum-deployment-target $MIN --output-format human-readable-text \
        --compilation-directory "$APP/Base.lproj" "$SB" > /dev/null
done
xcrun actool Explorer/Assets.xcassets --compile "$APP" --output-format human-readable-text \
    --errors --output-partial-info-plist "$BUILD/assets-info.plist" --app-icon AppIcon \
    --compress-pngs --development-region en --target-device iphone --platform iphoneos \
    --minimum-deployment-target $MIN > /dev/null
# The stub is an empty dylib CocoaPods generates; built again, for iOS 12.
xcrun -sdk iphoneos clang -x c -c /dev/null -target arm64-apple-ios$MIN -o "$BUILD/stub.o"
xcrun -sdk iphoneos clang -dynamiclib -target arm64-apple-ios$MIN \
    -install_name @rpath/Pods_Explorer.framework/Pods_Explorer -o "$STUB" "$BUILD/stub.o"
plutil -replace MinimumOSVersion -string $MIN "$APP/Info.plist"

# Every Mach-O in the app has to say iOS 12, or the phone will not load it.
BAD=$(find "$APP" -type f | while read -r F; do
    if file "$F" | grep -q Mach-O; then
        V=$(vtool -show-build "$F" | awk '/minos/ { print $2 }')
        [ "$V" = "$MIN" ] || echo "$F is built for iOS $V, not $MIN"
    fi
done)
[ -z "$BAD" ] || { echo "$BAD" >&2; exit 1; }

echo "==> choosing a profile and certificate"
# Prints: profile path, then signing identity hash. Writes the entitlements to sign with.
CHOICE=$(python3 -I - "$TEAM" "$BUNDLE" "$UDID" "$BUILD/entitlements.plist" <<'EOF'
import datetime, glob, hashlib, os, plistlib, subprocess, sys
team, bundle, udid, out = sys.argv[1:]
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
valid = set(subprocess.run(["security", "find-identity", "-v", "-p", "codesigning"],
                           capture_output=True, text=True).stdout.split())
best = None
for d in ("~/Library/Developer/Xcode/UserData/Provisioning Profiles", "~/Library/MobileDevice/Provisioning Profiles"):
    for f in glob.glob(os.path.join(os.path.expanduser(d), "*.mobileprovision")):
        raw = subprocess.run(["security", "cms", "-D", "-i", f], capture_output=True).stdout
        try: p = plistlib.loads(raw)
        except Exception: continue
        appid = p["Entitlements"].get("application-identifier", "")
        rank = 2 if appid == team + "." + bundle else 1 if appid == team + ".*" else 0
        if not rank or p["ExpirationDate"] <= now or udid not in p.get("ProvisionedDevices", []):
            continue
        certs = [hashlib.sha1(c).hexdigest().upper() for c in p["DeveloperCertificates"]]
        ident = next((c for c in certs if c in valid), None)
        if ident and (best is None or (rank, p["ExpirationDate"]) > best[0]):
            best = ((rank, p["ExpirationDate"]), f, ident, p)
if not best:
    sys.exit("no valid profile for %s.%s lists %s" % (team, bundle, udid))
_, f, ident, p = best
ent = dict(p["Entitlements"])
ent["application-identifier"] = team + "." + bundle
plistlib.dump(ent, open(out, "wb"))
print(f); print(ident)
print("profile", p["Name"], "expires", p["ExpirationDate"], file=sys.stderr)
EOF
)
PROFILE=$(echo "$CHOICE" | sed -n 1p)
IDENTITY=$(echo "$CHOICE" | sed -n 2p)

echo "==> signing"
cp "$PROFILE" "$APP/embedded.mobileprovision"
xattr -cr "$APP"
codesign -f -s "$IDENTITY" --generate-entitlement-der "$APP/Frameworks/Pods_Explorer.framework"
codesign -f -s "$IDENTITY" --entitlements "$BUILD/entitlements.plist" --generate-entitlement-der "$APP"
codesign -v --strict --deep "$APP"

echo "==> packaging"
mkdir -p "$BUILD/ipa/Payload"
cp -R "$APP" "$BUILD/ipa/Payload/"
( cd "$BUILD/ipa" && zip -qry "../$NAME.ipa" Payload )
echo "    $BUILD/$NAME.ipa"

if [ -n "$NO_INSTALL" ]; then
    exit 0
fi
echo "==> installing on $UDID"
ideviceinstaller -u "$UDID" install "$BUILD/$NAME.ipa"
