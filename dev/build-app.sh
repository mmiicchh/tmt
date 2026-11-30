#!/bin/bash
# Build tmt.app: release binary, Ghostty resources, icon and Info.plist, ad-hoc signed for this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d Frameworks/GhosttyKit.xcframework ] || { echo "The terminal engine is not built yet. Run dev/build-engine.sh first." >&2; exit 1; }
swift build -c release --arch arm64 --arch x86_64     # for both kinds of Mac
rm -rf tmt.app
mkdir -p tmt.app/Contents/MacOS tmt.app/Contents/Resources
cp .build/apple/Products/Release/tmt tmt.app/Contents/MacOS/tmt
cp -R Resources/ghostty Resources/terminfo tmt.app/Contents/Resources/

# Icon: every size macOS asks for, from the one drawing in assets/icon.png.
set=$(mktemp -d)/tmt.iconset
mkdir -p "$set"
for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon.png --out "$set/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) assets/icon.png --out "$set/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$set" -o tmt.app/Contents/Resources/tmt.icns

cp dev/Info.plist tmt.app/Contents/Info.plist
codesign --force --sign - tmt.app
echo "built $(pwd)/tmt.app"
