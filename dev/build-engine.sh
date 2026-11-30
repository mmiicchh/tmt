#!/bin/bash
# Build tmt's terminal engine from Ghostty's source: Frameworks/GhosttyKit.xcframework plus the
# resources it needs at run time (terminfo, themes, shell integration) in Resources/.
# Run once after cloning, and again after changing GHOSTTY_VERSION. Needs `brew install zig`
# (Ghostty 1.4 wants zig 0.17) and `xcodebuild -downloadComponent MetalToolchain` for the shaders.
set -euo pipefail
cd "$(dirname "$0")/.."
GHOSTTY_VERSION=v1.4.0
zig="$(brew --prefix zig)/bin/zig"
src=.build/ghostty-$GHOSTTY_VERSION

[ -d "$src" ] || git clone --depth 1 --branch "$GHOSTTY_VERSION" https://github.com/ghostty-org/ghostty "$src"
(cd "$src" && "$zig" build -Doptimize=ReleaseFast -Demit-xcframework=true -Demit-macos-app=false -Dxcframework-target=universal)

rm -rf Frameworks Resources
mkdir -p Frameworks Resources
cp -R "$src/macos/GhosttyKit.xcframework" Frameworks/
cp -R "$src/zig-out/share/ghostty" "$src/zig-out/share/terminfo" Resources/

# SwiftPM only links static libraries named lib*.a; Ghostty emits ghostty-internal.a.
cd Frameworks/GhosttyKit.xcframework
for a in */*.a; do
  b=$(basename "$a")
  case "$b" in lib*) continue ;; esac
  mv "$a" "$(dirname "$a")/lib$b"
  sed -i '' "s|<string>$b</string>|<string>lib$b</string>|" Info.plist
done
echo "built GhosttyKit $GHOSTTY_VERSION"
