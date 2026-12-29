#!/bin/bash
# Troca o app instalado pelo recem-compilado assim que ninguem estiver conectado.
cd "$(dirname "$0")"
PASTA="$PWD"
mkdir -p ~/Applications; touch registro.txt
# O lsof nao mostra conexoes do Network.framework; quem sabe e o registro do proprio app.
conectado() { pgrep -x CommandRemote >/dev/null && grep -E " conectado: | desconectado$| escutando em " registro.txt | tail -1 | grep -q " conectado: "; }
for i in $(seq 1 3600); do conectado || break; sleep 1; done
conectado && exit 1
launchctl bootout gui/$UID/local.command-remote-desktop 2>/dev/null; pkill -x CommandRemote; sleep 1
# Se ainda faltava bloquear o Mac, ele faz isso antes de sair.
for i in 1 2 3 4 5; do pgrep -x CommandRemote >/dev/null || break; sleep 1; done
ditto "build.noindex/Command Remote Desktop.app" ~/Applications/"Command Remote Desktop.app"
# Avisa o macOS, para o icone novo aparecer.
touch ~/Applications/"Command Remote Desktop.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f ~/Applications/"Command Remote Desktop.app"
# Abre sozinho quando voce entra no Mac, e reabre se cair (mas respeita o "Sair" do menu).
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
<key>StandardErrorPath</key><string>$PASTA/registro.txt</string>
</dict></plist>
P
launchctl bootstrap gui/$UID ~/Library/LaunchAgents/local.command-remote-desktop.plist
