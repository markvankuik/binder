#!/bin/zsh
# Builds Binder.app next to Package.swift.
set -euo pipefail
cd "${0:A:h}/.."
tools/fetch-assets.sh
swift build -c release --product Binder
app="$PWD/Binder.app"; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
new="$tmp/Binder.app"; mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Binder" "$new/Contents/MacOS/Binder"
cp -R Resources "$new/Contents/Resources/Library"
swift tools/icon.swift "$tmp/icon.png"
mkdir "$tmp/Binder.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$tmp/icon.png" --out "$tmp/Binder.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$tmp/icon.png" --out "$tmp/Binder.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/Binder.iconset" -o "$new/Contents/Resources/Binder.icns"
cat > "$new/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Binder</string>
<key>CFBundleIdentifier</key><string>io.github.markvankuik.binder</string>
<key>CFBundleExecutable</key><string>Binder</string>
<key>CFBundleIconFile</key><string>Binder</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$new"
rm -rf "$app"; mv "$new" "$app"
echo "Built $app"
