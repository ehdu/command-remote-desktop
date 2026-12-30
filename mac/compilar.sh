#!/bin/bash
# Compila e assina o Command Remote Desktop.app. Rodar no Mac, dentro desta pasta.
set -euo pipefail
cd "$(dirname "$0")"
APP="build.noindex/Command Remote Desktop.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# icone-local.png, se existir, e um icone so desta maquina (fora do Git).
IC=icone.png; [ -f icone-local.png ] && IC=icone-local.png
S=build.noindex/AppIcon.iconset; rm -rf "$S"; mkdir -p "$S"
for t in 16 32 128 256 512; do
  sips -z $t $t "$IC" --out "$S/icon_${t}x$t.png" >/dev/null
  sips -z $((t*2)) $((t*2)) "$IC" --out "$S/icon_${t}x$t@2x.png" >/dev/null
done
# Sem as duas menores: nelas o macOS nao reconhece o formato e poe uma moldura cinza. Ele reduz bem a partir das outras.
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
plutil -replace CFBundleShortVersionString -string "$(tr -d '[:space:]' < ../VERSAO)" "$APP/Contents/Info.plist" # a mesma do Windows

clang -c -fobjc-arc -O2 -mmacosx-version-min=14.0 TelaVirtual.m -o build.noindex/TelaVirtual.o
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header TelaVirtual.h *.swift build.noindex/TelaVirtual.o -o "$APP/Contents/MacOS/CommandRemote"
KC="$PWD/assinatura.keychain-db"
security unlock-keychain -p "$(cat assinatura.senha)" "$KC"
ID=$(security find-identity -p codesigning "$KC" | awk '/Command Remote Desktop Local/{print $2; exit}')
# runtime: sem isto, qualquer programa do Mac poe codigo dentro do app e usa as permissoes de tela e acessibilidade dele.
codesign --force --options runtime --sign "$ID" --keychain "$KC" --identifier local.command-remote-desktop "$APP"
codesign --verify --verbose "$APP"
F=$(codesign -d --verbose=2 "$APP" 2>&1); [[ "$F" == *"(runtime)"* ]] || { echo "ERRO: assinado sem runtime"; exit 1; }
codesign -d -r- "$APP"
echo COMPILOU
