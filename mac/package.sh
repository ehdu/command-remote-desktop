#!/bin/bash
# Creates the installer "Command Remote Desktop.pkg". Run it on the Mac. Installs nothing.
# It does not have Apple's paid signature: the first time, allow it in Settings > Privacy & Security.
set -euo pipefail
cd "$(dirname "$0")"
# With Windows line endings the installer's scripts do not run, and the installation fails halfway.
if grep -l $'\r' package/preinstall package/postinstall; then echo "ERROR: Windows line endings"; exit 1; fi
bash create-certificate.sh
bash build.sh
APP="build.noindex/Command Remote Desktop.app"; P=build.noindex/package; V=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
rm -rf "$P"; mkdir -p "$P/root" "$P/scripts"
ditto "$APP" "$P/root/Command Remote Desktop.app"
cp package/preinstall package/postinstall "$P/scripts/"; chmod 755 "$P/scripts/"*
# Without this the installer would put the app over another copy, instead of in the Applications folder.
pkgbuild --analyze --root "$P/root" "$P/components.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool false "$P/components.plist"
# Without this the installer would silently skip the app when the installed one has a higher number.
plutil -replace 0.BundleIsVersionChecked -bool false "$P/components.plist"
pkgbuild --root "$P/root" --component-plist "$P/components.plist" --scripts "$P/scripts" --install-location /Applications --identifier local.command-remote-desktop.pkg --version "$V" "$P/app.pkg" >/dev/null
cat > "$P/distribution.xml" <<X
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>Command Remote Desktop</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_localSystem="true" enable_anywhere="false" enable_currentUserHome="false"/>
  <volume-check><allowed-os-versions><os-version min="14.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="app"/></choices-outline>
  <choice id="app" title="Command Remote Desktop"><pkg-ref id="local.command-remote-desktop.pkg"/></choice>
  <pkg-ref id="local.command-remote-desktop.pkg" version="$V">app.pkg</pkg-ref>
</installer-gui-script>
X
productbuild --distribution "$P/distribution.xml" --package-path "$P" --resources package/resources "build.noindex/Command Remote Desktop.pkg" >/dev/null
rm -rf "$P"
echo "READY: $PWD/build.noindex/Command Remote Desktop.pkg ($V)"
