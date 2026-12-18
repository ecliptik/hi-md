#!/bin/sh
# Builds Hi-MD and installs it on your iPhone or iPad, this Mac, or both:
#
#   Scripts/deploy.sh [phone|mac|all]      (default: all)
#
# It signs in to Apple with an App Store Connect API key, so provisioning profiles are made and
# renewed without Xcode's account being signed in. Settings come from Config/Deploy.local.env
# (copy Config/Deploy.local.env.example); the team comes from Config/Signing.local.xcconfig.
# The .p8 is written to a private temporary folder for the build and removed on exit.
set -eu
cd "$(dirname "$0")/.."

ENV_FILE=Config/Deploy.local.env
if [ ! -f "$ENV_FILE" ]; then
    echo "Missing $ENV_FILE: copy Config/Deploy.local.env.example and fill it in." >&2
    exit 1
fi
. "./$ENV_FILE"
TARGET="${1:-all}"
case "$TARGET" in phone|mac|all) ;; *) echo "usage: $0 [phone|mac|all]" >&2; exit 2 ;; esac

KEY_DIR=$(mktemp -d)
chmod 700 "$KEY_DIR"
trap 'rm -rf "$KEY_DIR"' EXIT INT TERM
KEY="$KEY_DIR/AuthKey_${ASC_KEY_ID}.p8"
(umask 077; sh -c "$ASC_KEY_COMMAND" > "$KEY")
if ! grep -q "BEGIN PRIVATE KEY" "$KEY"; then
    echo "ASC_KEY_COMMAND didn't print a .p8 key." >&2
    exit 1
fi

build() { # scheme, destination, derived data folder
    xcodebuild build -project Minidisc.xcodeproj -scheme "$1" -destination "$2" -derivedDataPath "$3" \
        -allowProvisioningUpdates -authenticationKeyPath "$KEY" \
        -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" -quiet
}

deploy_phone() {
    if ! xcrun devicectl list devices 2>/dev/null | grep "$DEVICE_ID" | grep -q "available"; then
        echo "Device $DEVICE_ID isn't available: unlock it and check it's paired." >&2
        exit 1
    fi
    echo "Building for the device…"
    build Minidisc "id=$DEVICE_ID" build/device
    echo "Installing…"
    xcrun devicectl device install app --device "$DEVICE_ID" \
        build/device/Build/Products/Debug-iphoneos/Minidisc.app >/dev/null
    echo "Installed on $DEVICE_ID."
}

deploy_mac() {
    echo "Building the Mac app…"
    build MinidiscMac 'platform=macOS' build/mac
    NEW=build/mac/Build/Products/Debug/Hi-MD.app
    codesign --verify --deep --strict "$NEW"
    osascript -e 'tell application id "com.ecliptik.minidisc" to quit' 2>/dev/null || true
    sleep 2
    if [ -d /Applications/Hi-MD.app ]; then
        BACKUP="build/Hi-MD-backup-$(date +%Y%m%d-%H%M%S).app"
        mv /Applications/Hi-MD.app "$BACKUP"
        echo "Previous app moved to $BACKUP."
    fi
    ditto "$NEW" /Applications/Hi-MD.app
    codesign --verify --deep --strict /Applications/Hi-MD.app
    open /Applications/Hi-MD.app
    echo "Installed in /Applications."
}

case "$TARGET" in
    phone) deploy_phone ;;
    mac) deploy_mac ;;
    all) deploy_phone; deploy_mac ;;
esac
