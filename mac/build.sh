#!/bin/bash
# Builds and signs Command Remote Desktop.app. Run it on the Mac.
set -euo pipefail
cd "$(dirname "$0")"
APP="build.noindex/Command Remote Desktop.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# icone-local.png, if present, is an icon for this machine only (not in Git).
IC=icon.png; [ -f icone-local.png ] && IC=icone-local.png
S=build.noindex/AppIcon.iconset; rm -rf "$S"; mkdir -p "$S"
for t in 16 32 128 256 512; do
  sips -z $t $t "$IC" --out "$S/icon_${t}x$t.png" >/dev/null
  sips -z $((t*2)) $((t*2)) "$IC" --out "$S/icon_${t}x$t@2x.png" >/dev/null
done
# Without the two smallest: macOS does not recognise their format and adds a grey frame. It scales down well from the others.
rm "$S/icon_16x16.png" "$S/icon_32x32.png"
iconutil -c icns "$S" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.command-remote-desktop</string>
<key>CFBundleName</key><string>Command Remote Desktop</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>pt-BR</string><string>es</string></array>
<key>CFBundleExecutable</key><string>CommandRemote</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
EOF
plutil -replace CFBundleShortVersionString -string "$(tr -d '[:space:]' < ../VERSION)" "$APP/Contents/Info.plist" # same as on Windows

clang -c -fobjc-arc -O2 -mmacosx-version-min=14.0 VirtualDisplay.m -o build.noindex/VirtualDisplay.o
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header VirtualDisplay.h *.swift build.noindex/VirtualDisplay.o -o "$APP/Contents/MacOS/CommandRemote"
KC="$PWD/assinatura.keychain-db"
security unlock-keychain -p "$(cat assinatura.senha)" "$KC"
ID=$(security find-identity -p codesigning "$KC" | awk '/Command Remote Desktop Local/{print $2; exit}')
# runtime: without this, any program on the Mac could put code inside the app and use its screen and accessibility permissions.
codesign --force --options runtime --sign "$ID" --keychain "$KC" --identifier local.command-remote-desktop "$APP"
codesign --verify --verbose "$APP"
F=$(codesign -d --verbose=2 "$APP" 2>&1); [[ "$F" == *"(runtime)"* ]] || { echo "ERROR: signed without runtime"; exit 1; }
codesign -d -r- "$APP"
echo BUILT
