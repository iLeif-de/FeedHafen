#!/bin/bash
# Builds the app and installs it on every connected iPhone and iPad (D-020).
# Needs Config/Signing.local.xcconfig, unlocked devices and their developer mode.
# Usage: scripts/install.sh [build folder]
set -u
cd "$(dirname "$0")/.." || exit 1
out="${1:-${TMPDIR:-/tmp}/feedhafen-build}"
mkdir -p "$out"

xcodegen generate -q || exit 1
xcrun devicectl list devices --json-output "$out/devices.json" >/dev/null 2>&1 || { echo "No device list"; exit 1; }
status=0
while read -r id udid kind; do
    # Built for the device itself: only then does Xcode add a new one to the team's profile.
    # Each kind in its own folder: pictures are cut to the device, and a shared folder mixed them up after signing.
    build="$out/device-$kind"; app="$build/Build/Products/Debug-iphoneos/FeedHafen.app"
    if ! xcodebuild -scheme FeedHafen -destination "platform=iOS,id=$udid" -derivedDataPath "$build" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build >"$out/device.log" 2>&1 </dev/null; then
        status=1; echo "$kind: build FAILED"; grep 'error:' "$out/device.log" | cut -c1-300 | sort -u | head; continue
    fi
    if ! codesign --verify --deep --strict "$app" 2>/dev/null; then status=1; echo "$kind: signature BROKEN"; continue; fi
    if xcrun devicectl device install app --device "$id" "$app" >"$out/install.log" 2>&1 </dev/null; then
        echo "$kind: installed"
    else
        status=1; echo "$kind: FAILED"
        grep -q 'developer mode is not enabled' "$out/install.log" && echo "  Turn on Settings > Privacy & Security > Developer Mode."
        grep -E 'ERROR|NSLocalized' "$out/install.log" | cut -c1-250
    fi
done < <(python3 -I - "$out/devices.json" <<'PY'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h = d["hardwareProperties"]
    if h.get("reality") == "physical" and h.get("deviceType") in ("iPhone", "iPad") and d["connectionProperties"].get("tunnelState") != "unavailable":
        print(d["identifier"], h["udid"], h["deviceType"])
PY
)
exit $status
