#!/bin/bash
# Gera o instalador "Command Remote Desktop.pkg". Rodar no Mac, nesta pasta. Nao instala nada.
# Nao tem a assinatura paga da Apple: na primeira vez, libere em Ajustes > Privacidade e Seguranca.
set -euo pipefail
cd "$(dirname "$0")"
bash criar-assinatura.sh
bash compilar.sh
APP="build.noindex/Command Remote Desktop.app"; P=build.noindex/pacote; V=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
rm -rf "$P"; mkdir -p "$P/raiz" "$P/scripts"
ditto "$APP" "$P/raiz/Command Remote Desktop.app"
cp pacote/preinstall pacote/postinstall "$P/scripts/"; chmod 755 "$P/scripts/"*
# Sem isto o instalador poria o app em cima de outra copia, em vez de na pasta Aplicativos.
pkgbuild --analyze --root "$P/raiz" "$P/partes.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool false "$P/partes.plist"
# Sem isto o instalador pularia o app, sem avisar, quando o instalado tem numero maior.
plutil -replace 0.BundleIsVersionChecked -bool false "$P/partes.plist"
pkgbuild --root "$P/raiz" --component-plist "$P/partes.plist" --scripts "$P/scripts" --install-location /Applications --identifier local.command-remote-desktop.pkg --version "$V" "$P/app.pkg" >/dev/null
cat > "$P/distribuicao.xml" <<X
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Command Remote Desktop</title>
  <welcome file="inicio.html" mime-type="text/html"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_localSystem="true" enable_anywhere="false" enable_currentUserHome="false"/>
  <volume-check><allowed-os-versions><os-version min="14.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="app"/></choices-outline>
  <choice id="app" title="Command Remote Desktop"><pkg-ref id="local.command-remote-desktop.pkg"/></choice>
  <pkg-ref id="local.command-remote-desktop.pkg" version="$V">app.pkg</pkg-ref>
</installer-gui-script>
X
productbuild --distribution "$P/distribuicao.xml" --package-path "$P" --resources pacote/telas "build.noindex/Command Remote Desktop.pkg" >/dev/null
rm -rf "$P"
echo "PRONTO: $PWD/build.noindex/Command Remote Desktop.pkg ($V)"
