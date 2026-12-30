#!/bin/bash
# Tests of the Mac side. Builds a test copy (port 25251, this Mac only) and does not touch the installed app.
# The test copy accepts any password: never distribute it.
set -euo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
clang -c -fobjc-arc -O2 -mmacosx-version-min=14.0 VirtualDisplay.m -o "$T/VirtualDisplay.o"
swiftc -O -D TESTING -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header VirtualDisplay.h *.swift "$T/VirtualDisplay.o" -o "$T/CommandRemoteTest"
# Same protection as the real app: the tests below run with it, and outside code must not get in.
codesign --force --sign - "$T/CommandRemoteTest"
echo '#include <unistd.h>
__attribute__((constructor)) static void f(void) { write(1, "INVADED", 7); _exit(0); }' > "$T/outside.c"
clang -dynamiclib "$T/outside.c" -o "$T/outside.dylib"
invade() { DYLD_INSERT_LIBRARIES="$T/outside.dylib" "$T/CommandRemoteTest" units 2>/dev/null || true; }
[[ "$(invade)" == *INVADED* ]] || { echo "ERROR: the injection proof no longer works"; exit 1; }
codesign --force --options runtime --sign - "$T/CommandRemoteTest"
F=$(codesign -d --verbose=2 "$T/CommandRemoteTest" 2>&1); [[ "$F" == *runtime* ]] || { echo "ERROR: signed without runtime"; exit 1; }
# macOS SIP is what enforces it. With SIP off, as on GitHub's machines, no app is protected and the proof says nothing.
SIP=$(csrutil status 2>&1 || true)
if [[ "$SIP" != *"status: enabled"* ]]; then echo "SKIPPED outside code in the app: $SIP"
elif [[ "$(invade)" == *INVADED* ]]; then echo "ERROR: outside code got into the app"; exit 1
else echo "ok   outside code does not get into the app"; fi
"$T/CommandRemoteTest" units
mkdir "$T/files"; echo content > "$T/files/good.txt"; echo content > "$T/files/stuck.txt"
"$T/CommandRemoteTest" hang "$T/files"
"$T/CommandRemoteTest" letters
python3 test-session.py "$T/CommandRemoteTest"
echo TESTED
