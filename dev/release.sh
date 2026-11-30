#!/bin/bash
# Build tmt.app for other people's Macs: signed with a Developer ID, checked by Apple
# (notarized), and zipped into dist/, which git ignores. A Mac refuses a downloaded app
# that lacks either.
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate with its private key in the keychain
#   - Apple's notarization login, stored under the name in $TMT_NOTARY_PROFILE (default "tmt"):
#       xcrun notarytool store-credentials tmt --apple-id <Apple ID> --team-id <team id>
set -euo pipefail
cd "$(dirname "$0")/.."
profile=${TMT_NOTARY_PROFILE:-tmt}
identity=${TMT_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}
[ -n "$identity" ] || { echo "No Developer ID Application certificate in the keychain." >&2; exit 1; }

dev/build-app.sh
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' dev/Info.plist)
zip=dist/tmt-$version.zip
mkdir -p dist

# The hardened runtime is a condition of notarization. tmt needs no exceptions from it for
# itself: the terminal engine is linked in, and tmux runs as a separate program. The
# entitlements are for the programs in the terminal, which macOS treats as part of tmt.
codesign --force --options runtime --timestamp --entitlements dev/tmt.entitlements --sign "$identity" tmt.app
ditto -c -k --keepParent tmt.app "$zip"
xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
# Attach Apple's ticket to the app, so that it opens on a Mac that is offline, and zip that.
xcrun stapler staple tmt.app
ditto -c -k --keepParent tmt.app "$zip"
spctl --assess --type execute --verbose tmt.app
echo "built $(pwd)/$zip"
