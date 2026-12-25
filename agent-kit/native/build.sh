#!/bin/sh
# Build DrunkenGoddess.app: build.sh <simulator|device> [outdir]
set -e
cd "$(dirname "$0")"
MODE="${1:-simulator}"
OUT="${2:-build/$MODE}"
APP="$OUT/DrunkenGoddess.app"
SDK="iphonesimulator"; TARGET="arm64-apple-ios16.0-simulator"; PLAT="iPhoneSimulator"; SDKNAME="iphonesimulator"
if [ "$(uname -m)" = "x86_64" ]; then TARGET="x86_64-apple-ios16.0-simulator"; fi
if [ "$MODE" = "device" ]; then SDK="iphoneos"; TARGET="arm64-apple-ios16.0"; PLAT="iPhoneOS"; SDKNAME="iphoneos"; fi
rm -rf "$APP"; mkdir -p "$APP"
cp Info.plist "$APP/Info.plist"
cp -R Resources/. "$APP/"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string $PLAT" \
  -c "Add :DTPlatformName string $SDKNAME" -c "Add :UIDeviceFamily array" \
  -c "Add :UIDeviceFamily:0 integer 1" -c "Add :UIDeviceFamily:1 integer 2" "$APP/Info.plist" >/dev/null
xcrun -sdk "$SDK" swiftc -target "$TARGET" -parse-as-library ${SWIFT_OPT:--O} -module-name DrunkenGoddess \
  -framework UIKit -framework AVFoundation -framework CoreImage -framework CoreMedia \
  -framework Metal -framework MetalKit -framework QuartzCore -framework CoreVideo \
  Sources/*.swift -o "$APP/DrunkenGoddess"
if [ "$MODE" = "device" ]; then /usr/bin/codesign --force --sign - --timestamp=none "$APP"; fi
echo "built $APP"
