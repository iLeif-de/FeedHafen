#!/bin/bash
# Archives the app for iOS and macOS and, only with --upload, sends both to App Store Connect for TestFlight (D-032).
# Needs Config/Signing.local.xcconfig, an Apple ID in Xcode's account settings and the app's entry in App Store Connect.
# --upload first runs all checks and raises the build number, and commits that number at the end.
# Usage: scripts/testflight.sh [--upload]
set -u
cd "$(dirname "$0")/.." || exit 1
case "${1:-}" in "" | --upload) ;; *) echo "Usage: scripts/testflight.sh [--upload]"; exit 2 ;; esac
[ -f Config/Signing.local.xcconfig ] || { echo "Config/Signing.local.xcconfig is missing"; exit 1; }
out="${TMPDIR:-/tmp}/feedhafen-testflight"
mkdir -p "$out"

if [ "${1:-}" = --upload ]; then
    # So every uploaded build matches a commit.
    [ -z "$(git status --porcelain)" ] || { echo "Commit your changes first"; exit 1; }
    scripts/check.sh || { echo "Checks failed, nothing uploaded"; exit 1; }
    old=$(sed -nE 's/^ *CURRENT_PROJECT_VERSION: "([0-9]+)".*/\1/p' project.yml)
    [[ "$old" =~ ^[0-9]+$ ]] || { echo "No build number in project.yml"; exit 1; }
    build=$((old + 1))
    sed -i '' -E "s/^( *CURRENT_PROJECT_VERSION: )\"$old\"/\1\"$build\"/" project.yml
fi
xcodegen generate -q || exit 1

# Provisioning updates: the share extension and its app group have to be known to Apple.
archive() { # platform
    xcodebuild -scheme FeedHafen -configuration Release -destination "generic/platform=$1" -derivedDataPath "$out/dd-$1" \
        -archivePath "$out/$1.xcarchive" -allowProvisioningUpdates -quiet archive >"$out/archive-$1.log" 2>&1 && echo "$1: archived" && return
    echo "$1: archive FAILED"; grep 'error:' "$out/archive-$1.log" | cut -c1-300 | sort -u | head; return 1
}
archive iOS & ios=$!
archive macOS & mac=$!
wait $ios; status=$?
wait $mac || status=1
if [ $status != 0 ]; then
    [ "${1:-}" = --upload ] && git checkout -q -- project.yml && xcodegen generate -q
    exit 1
fi
[ "${1:-}" = --upload ] || { echo "Nothing uploaded. Archives: $out"; exit 0; }

cat >"$out/options.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
for platform in iOS macOS; do
    # Only the system's tools: packaging fails with "Copy failed" when Homebrew's rsync comes first.
    if PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive -archivePath "$out/$platform.xcarchive" -exportPath "$out/export-$platform" \
        -exportOptionsPlist "$out/options.plist" -allowProvisioningUpdates >"$out/upload-$platform.log" 2>&1; then
        echo "$platform: uploaded"
    else
        status=1; echo "$platform: upload FAILED"; grep -i 'error' "$out/upload-$platform.log" | cut -c1-400 | sort -u | head
    fi
done
# Kept even if one upload failed: Apple may already know the number.
git commit -qm "chore: TestFlight build $build" -- project.yml
echo "Build $build"
exit $status
