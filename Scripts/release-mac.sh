#!/bin/sh
# Builds a notarized Hi-MD.dmg of the Mac app for a GitHub release.
#
# The app is archived in Release, exported with Developer ID signing, put in a .dmg with an
# Applications link, and the .dmg is signed, notarized and stapled, so it opens without
# Gatekeeper's Open Anyway step. It needs a paid Apple Developer Program team (set in
# Config/Signing.local.xcconfig) with a "Developer ID Application" certificate in the keychain,
# and notarization credentials saved once in the keychain:
#
#   xcrun notarytool store-credentials team-notary --team-id <TEAM_ID> \
#       --apple-id <apple-id> --password <app-specific password>
#   # or, with an App Store Connect API key:
#   xcrun notarytool store-credentials team-notary --key <AuthKey_ID.p8> --key-id <ID> --issuer <issuer>
#
# NOTARY_PROFILE picks another saved profile name; SKIP_NOTARIZE=1 builds and signs only;
# REQUIRE_SIGNER="Developer ID Application: <name> (<TEAM_ID>)" refuses any other certificate.
# The result is build/release/Hi-MD-<version>.dmg, and its SHA-256 is printed for the notes.
set -eu
cd "$(dirname "$0")/.."

OUT=build/release
ARCHIVE="$OUT/Hi-MD.xcarchive"
EXPORT="$OUT/export"
PROFILE="${NOTARY_PROFILE:-team-notary}"

settings=$(xcodebuild -showBuildSettings -project Minidisc.xcodeproj -scheme MinidiscMac \
    -configuration Release -destination 'generic/platform=macOS' 2>/dev/null)
setting() { printf '%s\n' "$settings" | sed -n "s/^ *$1 = //p" | head -1; }
VERSION=$(setting MARKETING_VERSION)
TEAM=$(setting DEVELOPMENT_TEAM)
if [ -z "$TEAM" ]; then
    echo "No DEVELOPMENT_TEAM: create Config/Signing.local.xcconfig (see README)." >&2
    exit 1
fi
DMG="$OUT/Hi-MD-$VERSION.dmg"

rm -rf "$ARCHIVE" "$EXPORT" "$DMG" "$OUT/dmg"
mkdir -p "$OUT"

echo "Archiving Hi-MD ${VERSION}…"
xcodebuild archive -project Minidisc.xcodeproj -scheme MinidiscMac -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" -allowProvisioningUpdates -quiet

cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>$TEAM</string>
</dict>
</plist>
EOF

echo "Exporting with Developer ID…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates -quiet
APP="$EXPORT/Hi-MD.app"
codesign --verify --deep --strict "$APP"
# The certificate's name is public in the signature. Sign the .dmg with the same certificate as
# the app, and with REQUIRE_SIGNER set, stop unless that is the one named.
IDENTITY=$(codesign -dv --verbose=2 "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)
echo "Signed by: $IDENTITY"
if [ -n "${REQUIRE_SIGNER:-}" ] && [ "$IDENTITY" != "$REQUIRE_SIGNER" ]; then
    echo "Expected \"$REQUIRE_SIGNER\"; remove or revoke the other Developer ID certificate." >&2
    exit 1
fi

echo "Making ${DMG}…"
mkdir -p "$OUT/dmg"
ditto "$APP" "$OUT/dmg/Hi-MD.app"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -quiet -volname "Hi-MD $VERSION" -srcfolder "$OUT/dmg" -fs APFS -format ULFO "$DMG"
rm -rf "$OUT/dmg"
codesign --sign "$IDENTITY" --timestamp "$DMG"

if [ "${SKIP_NOTARIZE:-0}" = 1 ]; then
    echo "Skipped notarization (SKIP_NOTARIZE=1)."
else
    echo "Notarizing (profile $PROFILE)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi

echo "$DMG"
shasum -a 256 "$DMG"
