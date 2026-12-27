#!/bin/zsh
# Builds the app, makes the icon, signs it, and installs it to /Applications.
# Run: ./build.sh               build and install
#      ./build.sh --no-install  build only (used by CI and release.sh)
set -e
cd "$(dirname "$0")"

# --- icon: Icon/icon_1024.png (made by Icon/prepare_icon.swift from Icon/icon_source.png) -> AppIcon.icns
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Icon/icon_1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Icon/icon_1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o build/AppIcon.icns

# --- app
swift build -c release
APP="build/Tomster Commander.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/TomsterCommander "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp build/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/map "$APP/Contents/Resources/"
cp -R Resources/spire "$APP/Contents/Resources/"
cp -R Vendor/ntfs "$APP/Contents/Resources/"            # NTFS writing: ntfs-3g and FUSE-T, see Vendor/ntfs/NOTICE.txt
# The app is for Apple Silicon only, so the Intel halves of FUSE-T are left out (each half keeps its own signature).
for f in go-nfsv4 libfuse-t.dylib; do
  lipo "Vendor/ntfs/$f" -thin arm64 -output "$APP/Contents/Resources/ntfs/$f"
done
# Stable self-signed identity keeps the Accessibility / Full Disk Access permissions across rebuilds.
if security find-identity -p codesigning | grep -q "Tomster Commander Dev"; then
  codesign --force --sign "Tomster Commander Dev" "$APP"
else
  echo "Certificate 'Tomster Commander Dev' not found - signing ad hoc (permissions will reset on each build)"
  codesign --force --sign - "$APP"
fi

# --- install
if [[ "$1" == "--no-install" ]]; then echo "Built $APP (not installed)"; exit 0; fi
rm -rf "/Applications/TomsterCommander.app"   # old name
rm -rf "/Applications/Tomster Commander.app"
ditto "$APP" "/Applications/Tomster Commander.app"
echo "Built $APP and installed /Applications/Tomster Commander.app"
