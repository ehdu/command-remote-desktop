#!/bin/bash
# First installation, or update, of Command Remote Desktop. Run on the Mac: bash install.sh
set -euo pipefail
cd "$(dirname "$0")"
xcode-select -p >/dev/null 2>&1 || { echo "Apple's tools are missing. Run: xcode-select --install"; exit 1; }
[ "$(uname -m)" = arm64 ] || { echo "Only Macs with an Apple chip (M1 or later) are supported."; exit 1; }
bash create-certificate.sh
bash build.sh
echo "Installing (if someone is connected, it waits for them to disconnect)..."
bash update.sh
echo
echo "Done. Allow Command Remote Desktop in Settings > Privacy & Security:"
echo "  1. Screen & System Audio Recording"
echo "  2. Accessibility"
