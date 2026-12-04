#!/bin/bash
# Downloads MobileVLCKit (official VideoLAN build, the one CocoaPods uses) into vendor/, checked by its sha256.
# VLCKit plays what AVPlayer can't: raw MPEG-TS live streams, MKV / AVI films, many audio codecs.
set -euo pipefail
VERSION=3.7.5
URL="https://download.videolan.org/pub/cocoapods/prod/MobileVLCKit-3.7.5-a213fd11-6de05adc.tar.xz"
SHA=a76f7a6cfcde4209b56f943e6e18400659d8a7a93ff482f8b1d059468d11e6be
mkdir -p vendor
if [ ! -d vendor/MobileVLCKit.xcframework ]; then
  tmp=$(mktemp -d)
  curl -fsSL --retry 3 -o "$tmp/vlc.tar.xz" "$URL"
  echo "$SHA  $tmp/vlc.tar.xz" | shasum -a 256 -c -
  tar -xJf "$tmp/vlc.tar.xz" -C "$tmp"
  src=$(find "$tmp" -maxdepth 4 -type d -name MobileVLCKit.xcframework | head -1)
  cp -R "$src" vendor/
  [ -f "$(dirname "$src")/COPYING.txt" ] && cp "$(dirname "$src")/COPYING.txt" vendor/VLCKit-COPYING.txt || true
  rm -rf "$tmp"
fi
echo "MobileVLCKit $VERSION slices:"; ls vendor/MobileVLCKit.xcframework
bin=$(find vendor/MobileVLCKit.xcframework -path "*ios-arm64/*" -name MobileVLCKit -type f | head -1)
[ -n "$bin" ] && file "$bin" | cut -c1-160
find vendor/MobileVLCKit.xcframework -name module.modulemap | head -2
