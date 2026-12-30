# User guide

[Português](pt-BR/guide.md) · [Back to the README](../README.md)

- **Name your Macs** under **Show options → General**. You can then type the name instead of the address.
- **Pin the app to the taskbar** and right-click it to see your recent Macs. One click connects, if the password is saved.
- **Turn remote access on or off** with the switch at the top of the app's menu on the Mac.

## Keyboard

| On Windows | On the Mac |
|---|---|
| Left `Ctrl` or `Windows` key | `⌘ Command` |
| Right `Ctrl` | `⌃ Control` |
| `Alt` | `⌥ Option` |
| `Alt+Tab` | Switch apps |
| `Win+Space` | Spotlight |
| `Win+Ctrl+Q` | Lock the Mac |
| `Ctrl+Alt+Enter` | Full screen on or off |

## All the options

They are under **Show options**, in the connection window.

| Tab | Option | What it does |
|---|---|---|
| General | Name of this Mac | Shown next to the address and in the window title |
| | Remove this computer | Deletes that Mac's address, password and options from the PC |
| Display | Resolution | Size of the Mac's screen, or keep the one it uses |
| | Scale | Larger text, menus and windows, still sharp |
| | Open in full screen | Starts in full screen |
| | Quality | Automatic, best, balanced or data saver |
| Local Resources | Key combinations | Where `Alt+Tab` and the Windows key act |
| | Clipboard | Copy text, pictures and files between the two |
| | Mac sound | Plays the Mac's sound on the PC |
| Privacy | Lock when I disconnect | Closing the window locks the Mac at once. If the network drops, it can wait 1 or 5 minutes for you |
| | Black out the Mac's monitor | Keeps it black while you use the Mac |
| App | App theme | Same as Windows, light or dark |
| | Tell me about new versions | Asks GitHub once a day. Installs nothing |

<picture><source media="(prefers-color-scheme: dark)" srcset="en/options-dark.png"><img src="en/options.png" alt="The five option tabs: general, display, local resources, privacy, app"></picture>

## A Mac that nobody is near

- Keep it awake and have it start again after a power failure: `sudo pmset -a sleep 0 autorestart 1`.
- After a restart, the app opens only when the user session does. That takes **automatic login**, which macOS does not allow with **FileVault** on. Without FileVault the disk is not encrypted: decide what matters more to you.
- Keep a second way in, such as SSH.

## Updating

Download the new files and open them the same way. On the Mac, end the remote connection first and sit in front of it: the keychain question can come back, and nobody can connect until it is answered.

## Uninstall

On the Mac:

```bash
launchctl bootout gui/$UID/local.command-remote-desktop
rm ~/Library/LaunchAgents/local.command-remote-desktop.plist
sudo rm -r "/Applications/Command Remote Desktop.app"
```

If you built it yourself, the app is in `~/Applications`: delete it there, and the cloned folder too. On Windows, delete the `.exe` and the folder `%LOCALAPPDATA%\CommandRemoteDesktop`.
