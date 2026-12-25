#!/bin/sh
# Package build/device/DrunkenGoddess.app into an unsigned IPA and print its details.
set -e
cd "$(dirname "$0")"
APP="build/device/DrunkenGoddess.app"
OUT="${1:-DrunkenGoddess.ipa}"
test -d "$APP"
rm -rf build/ipa && mkdir -p build/ipa/Payload
cp -R "$APP" build/ipa/Payload/
(cd build/ipa && zip -qry "../../$OUT" Payload)
ls -la "$OUT"
shasum -a 256 "$OUT"
unzip -l "$OUT" | head -12
