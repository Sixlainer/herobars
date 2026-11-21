#!/bin/sh
# SIGN_IDENTITY=- signs ad hoc; NOTARY_PROFILE=<keychain profile> notarizes.
set -eu

cd "$(dirname "$0")"

IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
MIN_MACOS="${MIN_MACOS:-14.0}"
OUT=dist
BUILD="$OUT/build"
CLI=busy-beacon-helper
APP="$OUT/Hero Bars.app"
APP_ZIP="$OUT/HeroBars-macos.zip"
CLI_ZIP="$OUT/$CLI-macos.zip"

rm -rf "$OUT"
mkdir -p "$BUILD"

universal() {
  output=$1
  shift
  for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos$MIN_MACOS" "$@" -o "$BUILD/build-$arch"
  done
  lipo -create "$BUILD/build-arm64" "$BUILD/build-x86_64" -output "$output"
  rm "$BUILD/build-arm64" "$BUILD/build-x86_64"
}

universal "$OUT/$CLI" Sources/Beacon.swift Sources/CommandLine.swift
"$OUT/$CLI" --selftest

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
universal "$APP/Contents/MacOS/HeroBars" Sources/Beacon.swift Sources/Addon.swift Sources/Bar.swift Sources/App.swift
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R ../addon/BusyBeacon "$APP/Contents/Resources/BusyBeacon"

swift tools/make-icon.swift "$BUILD/icon.png"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$BUILD/icon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size * 2))" "$((size * 2))" "$BUILD/icon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$BUILD"

if [ "$IDENTITY" = "-" ]; then
  codesign --force --sign - "$OUT/$CLI"
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp \
    --identifier io.github.herobars.busy-beacon-helper --sign "$IDENTITY" "$OUT/$CLI"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict --verbose=2 "$OUT/$CLI"
codesign --verify --strict --deep --verbose=2 "$APP"

ditto -c -k "$OUT/$CLI" "$CLI_ZIP"
ditto -c -k --keepParent "$APP" "$APP_ZIP"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$CLI_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun notarytool submit "$APP_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  ditto -c -k --keepParent "$APP" "$APP_ZIP"
else
  echo "Not notarized: set NOTARY_PROFILE to a notarytool keychain profile."
fi

echo "Done: $APP_ZIP and $CLI_ZIP"
