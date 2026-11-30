#!/bin/bash
# Runs the iOS player-state serializer (Classes/PlayerState/PlayerState.swift)
# against player states the Spotify app can send but the SDK headers say it
# cannot: a context URI that is nil, empty or has no colon, and a nil track,
# artist, album, image id, playback options or restrictions.
#
# The plugin has no Swift test target, and the serializer imports Flutter only
# through its callers, so this compiles PlayerState.swift and Dictionary.swift
# on their own against the vendored SpotifyiOS headers, with Objective-C fakes
# for the objects the Spotify app hands over. Each case runs in its own
# process on a booted iOS simulator, since a trap ends the process, and is
# built twice: -Onone (what a debug app compiles the plugin with) and -O.
#
# Each case must emit payloads/<case>.json exactly. The Dart models are tested
# against the same files, by ios_player_state_payload_test.dart in
# spotify_sdk_platform_interface, so a payload changed here changes there too.
#
# Usage: run.sh            (uses the first booted iPhone simulator)
#        DEVICE=<udid> run.sh
# Exits non-zero unless every payload ran and matched at both levels.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
IOS=$HERE/../../ios/spotify_sdk_ios
CLASSES=$IOS/Classes
FWDIR=$IOS/ios-sdk/SpotifyiOS.xcframework/ios-arm64_x86_64-simulator
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
TARGET=$(uname -m)-apple-ios15.0-simulator
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

DEVICE=${DEVICE:-$(xcrun simctl list devices booted | grep -m1 -o 'iPhone[^(]*([0-9A-F-]*)' | grep -o '[0-9A-F-]\{36\}')}
if [ -z "$DEVICE" ]; then
  echo "No booted iPhone simulator. Boot one (xcrun simctl boot <udid>) or pass DEVICE=<udid>." >&2
  exit 2
fi

# The payload files are the list of what must run. Taking it from the binary
# would let one that cannot start, or a device that is not booted, run nothing.
EXPECTED=$(cd "$HERE/payloads" && ls *.json | sed 's/\.json$//' | LC_ALL=C sort)
if [ -z "$EXPECTED" ]; then
  echo "No payloads in $HERE/payloads." >&2
  exit 2
fi

xcrun --sdk iphonesimulator clang -fobjc-arc -target "$TARGET" -isysroot "$SDK" -F "$FWDIR" \
  -c "$HERE/Fakes.m" -o "$OUT/Fakes.o" || exit 2

failed=0
for opt in -Onone -O; do
  xcrun --sdk iphonesimulator swiftc $opt -target "$TARGET" -sdk "$SDK" -F "$FWDIR" \
    -import-objc-header "$HERE/Fakes.h" \
    "$HERE/main.swift" "$CLASSES/PlayerState/PlayerState.swift" "$CLASSES/Extension/Dictionary.swift" \
    "$OUT/Fakes.o" -framework SpotifyiOS -Xlinker -rpath -Xlinker "$FWDIR" \
    -o "$OUT/harness$opt" || exit 2

  listed=$(xcrun simctl spawn "$DEVICE" "$OUT/harness$opt")
  code=$?
  if [ $code -ne 0 ]; then
    echo "FAIL $opt: the harness did not start on $DEVICE (exit $code)" >&2
    exit 2
  fi
  if [ "$(echo "$listed" | LC_ALL=C sort)" != "$EXPECTED" ]; then
    echo "FAIL $opt: the cases in main.swift and the files in payloads/ differ" >&2
    diff <(echo "$listed" | LC_ALL=C sort) <(echo "$EXPECTED") >&2
    exit 2
  fi

  passed=0
  total=0
  for name in $EXPECTED; do
    total=$((total + 1))
    output=$(xcrun simctl spawn "$DEVICE" "$OUT/harness$opt" "$name" "$HERE/payloads/$name.json" 2>&1)
    code=$?
    if [ $code -eq 0 ] && grep -qx "matches $name.json" <<< "$output"; then
      passed=$((passed + 1))
      echo "ok   $opt $name"
    else
      failed=1
      echo "FAIL $opt $name (exit $code): $output"
    fi
  done
  echo "$opt: $passed of $total passed"
done
exit $failed
