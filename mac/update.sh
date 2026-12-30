#!/bin/bash
# Replaces the installed app with the freshly built one as soon as nobody is connected.
cd "$(dirname "$0")"
FOLDER="$PWD"
mkdir -p ~/Applications; touch registro.txt
# lsof does not show Network.framework connections; the app's own log is what knows.
# Up to 0.0.24 the log was in Portuguese, and that is the version being replaced the first time.
connected() { pgrep -x CommandRemote >/dev/null && grep -E " connected: | disconnected$| listening on | conectado: | desconectado$| escutando em " registro.txt | tail -1 | grep -qE " connected: | conectado: "; }
for i in $(seq 1 3600); do connected || break; sleep 1; done
connected && exit 1
launchctl bootout gui/$UID/local.command-remote-desktop 2>/dev/null; pkill -x CommandRemote; sleep 1
# If the Mac still had to be locked, the app does it before quitting.
for i in 1 2 3 4 5; do pgrep -x CommandRemote >/dev/null || break; sleep 1; done
ditto "build.noindex/Command Remote Desktop.app" ~/Applications/"Command Remote Desktop.app"
# Tells macOS, so the new icon shows up.
touch ~/Applications/"Command Remote Desktop.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f ~/Applications/"Command Remote Desktop.app"
# Opens by itself when you sign in to the Mac, and reopens if it crashes (but respects "Quit" in the menu).
mkdir -p ~/Library/LaunchAgents
tail -c 200000 registro.txt > r.tmp 2>/dev/null && mv r.tmp registro.txt
cat > ~/Library/LaunchAgents/local.command-remote-desktop.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.command-remote-desktop</string>
<key>ProgramArguments</key><array><string>$HOME/Applications/Command Remote Desktop.app/Contents/MacOS/CommandRemote</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
<key>LimitLoadToSessionType</key><string>Aqua</string>
<key>StandardErrorPath</key><string>$FOLDER/registro.txt</string>
</dict></plist>
P
launchctl bootstrap gui/$UID ~/Library/LaunchAgents/local.command-remote-desktop.plist
