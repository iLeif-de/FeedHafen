#!/bin/bash
# Runs the package tests, also optimized as in the installed app, and the app builds for Mac and iPhone/iPad.
# Full logs stay in the build folder.
# Usage: scripts/check.sh [build folder]
set -u
cd "$(dirname "$0")/.." || exit 1
out="${1:-${TMPDIR:-/tmp}/feedhafen-build}"
mkdir -p "$out"

xcodegen generate -q || exit 1
swift test --package-path Packages/SocialCore --scratch-path "$out/package" >"$out/tests.log" 2>&1 &
tests=$!
swift test -c release -Xswiftc -enable-testing --package-path Packages/SocialCore --scratch-path "$out/package-release" >"$out/tests-release.log" 2>&1 &
release=$!
xcodebuild -scheme FeedHafen -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$out/app" -quiet build >"$out/build.log" 2>&1 &
build=$!
xcodebuild -scheme FeedHafen -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$out/ios" -quiet build >"$out/ios.log" 2>&1 &
ios=$!

problems() { grep -E 'error:|recorded an issue|Test run with|virtual function|Fatal error' "$1" | cut -c1-300 | sort -u | head -20; }

status=0
if wait "$tests"; then echo "Tests: ok"; else status=1; echo "Tests: FAILED"; problems "$out/tests.log"; fi
if wait "$release"; then echo "Tests optimized: ok"; else status=1; echo "Tests optimized: FAILED"; problems "$out/tests-release.log"; fi
if wait "$build"; then echo "Build: ok"; else status=1; echo "Build: FAILED"; problems "$out/build.log"; fi
if wait "$ios"; then echo "Build iOS: ok"; else status=1; echo "Build iOS: FAILED"; problems "$out/ios.log"; fi
# Without it the first video crashes, which no test would notice.
for app in "$out/app/Build/Products/Debug/FeedHafen.app/Contents/MacOS" "$out/ios/Build/Products/Debug-iphonesimulator/FeedHafen.app"; do
    if ! otool -L "$app"/FeedHafen* 2>/dev/null | grep -q '/AVKit.framework/'; then status=1; echo "AVKit: MISSING in $app"; fi
done
exit $status
