#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" != "--guarded" && -x "$HOME/.local/bin/ze-heavy-guard" ]]; then
  exec "$HOME/.local/bin/ze-heavy-guard" -- /bin/bash Scripts/build-app.sh --guarded
fi
version=0.9.1
cache="$PWD/.build/adapter"
archive="$cache/adapter-$version.tar.gz"
mkdir -p "$cache" build
if [[ ! -f "$archive" ]]; then
  curl -fsSL --retry 3 "https://codeload.github.com/ungive/mediaremote-adapter/tar.gz/refs/tags/v$version" -o "$archive.part"
  mv "$archive.part" "$archive"
fi
echo "f8f5e10fe179740d33fe5f70742e8fd042a2879241877e750be6c74c13a0e385  $archive" | shasum -a 256 -c -
stage=$(mktemp -d "$PWD/build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
tar -xzf "$archive" -C "$stage"
src="$stage/mediaremote-adapter-$version"
app="$stage/Atoll.app"
bundle="$app/Contents"
framework="$bundle/Frameworks/MediaRemoteAdapter.framework"
lib="$framework/Versions/A"
mkdir -p "$bundle/MacOS" "$bundle/Resources" "$lib/Resources"
swift build -c release -j 2 --product Atoll
cp "$(swift build -c release --show-bin-path)/Atoll" "$bundle/MacOS/"
cp Scripts/Info.plist "$bundle/"
cp "$src/bin/mediaremote-adapter.pl" "$bundle/Resources/"
cp "$src/LICENSE" "$bundle/Resources/MediaRemoteAdapter-LICENSE"
cp LICENSE "$bundle/Resources/Atoll-LICENSE"
swift Scripts/Icon.swift "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$bundle/Resources/AppIcon.icns"
xcrun clang -dynamiclib -O2 -arch arm64 -mmacosx-version-min=27.0 -fobjc-arc \
  -install_name '@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter' \
  -I"$src/include" -I"$src/src" "$src"/src/{adapter,private,utility}/*.m Scripts/ParentExit.m \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers -o "$lib/MediaRemoteAdapter"
cat > "$lib/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleVersion</key><string>$version</string>
</dict></plist>
PLIST
ln -s A "$framework/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$framework/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$framework/Resources"
codesign --force --sign - "$framework"
Scripts/sign-local.sh "$app"
codesign --verify --deep --strict --verbose=2 "$app"
mv -f build/Atoll.app "$stage/previous.app" 2>/dev/null || test ! -e build/Atoll.app
mv "$app" build/Atoll.app
echo "$PWD/build/Atoll.app"
