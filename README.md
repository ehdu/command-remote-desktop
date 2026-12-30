<div align="center">
<img src="docs/icone.png" width="112" alt="">

# Command Remote Desktop

**Your Mac, from Windows. No account, no cloud.**

[Português](README.pt-BR.md) · [Install](#install) · [Features](#features) · [Roadmap](ROADMAP.md) · [Security](SECURITY.md)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/en/login-dark.png"><img src="docs/en/login.png" width="438" alt="Connection window: computer, user, password"></picture>
</div>

Command Remote Desktop has two parts: a small app on the **Mac** you want to reach, and a single `.exe` on the **Windows** PC in front of you. They talk directly and encrypted, on your home network or over a VPN of yours such as [Tailscale](https://tailscale.com). The app needs no account; Tailscale, if you use it, has its own.

> **Status: early (0.0.24).** Tested on few machines.

## Features

**Picture and sound**
- Hardware HEVC video, up to 60 fps, that adapts to the network
- The Mac takes the resolution you choose, through a virtual display, so text stays sharp. Retina when Windows is scaled to 150% or more
- Mac sound on your PC
- Full screen with an auto-hiding bar like the one in Windows Remote Desktop

**Keyboard and mouse**
- Types the *character* you typed, so the two computers can use different keyboard layouts
- Shortcuts you already know: `Ctrl+C` on Windows is `⌘C` on the Mac
- Choose where `Alt+Tab` and the Windows key go: the Mac, the PC, or the Mac only in full screen
- Horizontal scroll and side mouse buttons

**Copy and paste**
- Text, pictures and files, both ways, with progress. Can be turned off

**Security and privacy**
- Encrypted connection (TLS). Windows checks the Mac's identity before sending the password
- Signs in with your Mac account and unlocks the Mac for you
- Turns the Mac's own monitor black while you are connected
- Locks the Mac when you disconnect (if the network drops, you choose how long it waits for you), and also if the Mac app quits midway

**Comfort**
- Reconnects by itself after a network drop
- Tells you when there is a new version, without installing anything. Can be turned off
- Remembers several Macs, each with its own name and options
- English, Portuguese and Spanish, following the language of your Windows and of your Mac
- On the Mac, it lives in the menu bar; the Dock icon can hide or stay
- Light and dark themes in the Windows 11 style, following Windows or set by you
- Starts with the Mac session, and the window closes by itself when the Mac restarts

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/en/options-dark.png"><img src="docs/en/options.png" alt="The five option tabs: general, display, local resources, privacy, app"></picture>

## Requirements

| | Mac (the computer you reach) | Windows (the one you use) |
|---|---|---|
| System | macOS 14 or later, Apple silicon | Windows 10 or 11, 64-bit |
| Network | The same network, or a VPN such as Tailscale | The same |
| Tested on | macOS 27, Mac mini M4 and M6 | Windows 11 |

The PC needs a GPU that decodes HEVC. Most from the last ten years do; some also need the *HEVC Video Extensions* from the Microsoft Store.

## Install

Download the two files from the [latest release](https://github.com/ehdu/command-remote-desktop/releases/latest): the `.pkg` for the Mac and the `.exe` for Windows.

### 1. On the Mac

1. Open the `.pkg`. macOS says it could not verify it: close the warning, go to **System Settings → Privacy & Security** and click **Open Anyway**.
2. Follow the installer. At the end the app opens and shows you the two permissions to allow: **Screen & System Audio Recording** and **Accessibility**.
3. If macOS asks about a key in your keychain, type your Mac password and click **Always Allow**.

### 2. On Windows

Open the `.exe`. There is nothing to install. If Windows shows a warning, click **More info → Run anyway**.

### 3. Connect

1. On the Mac, click the app's icon in the menu bar, then **Settings**. The **Connection** tab shows the address and **this Mac's code**.
2. On Windows, type that address and your **Mac user name and password**, and click **Connect**.
3. The first time, compare the code on the two screens and continue only if they match.

**Away from home**, use Tailscale or another VPN on both computers. Do not open a port on your router: the app refuses anyone coming straight from the internet.

<details>
<summary><b>Updating</b></summary>

Download the new files and open them the same way. On the Mac, end the remote connection first and sit in front of it: the keychain question can come back, and nobody can connect until it is answered.
</details>

<details>
<summary><b>Why the warnings, and how to check the files</b></summary>

The files do not have Apple's and Microsoft's paid signatures yet. Apple's [will come](ROADMAP.md#committed-the-apple-signature). Download only from this repository, and compare the SHA-256 with the one shown in the release:

```powershell
Get-FileHash "Command Remote Desktop Connection.exe"
```
```bash
shasum -a 256 "Command Remote Desktop.pkg"
```
</details>

<details>
<summary><b>Build it yourself</b></summary>

On the Mac, with the Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop/mac
bash instalar.sh
```

Keep the folder: updates are built from it, and it holds the certificate that makes macOS remember the permissions. To create a `.pkg` instead, run `bash empacotar.sh`. When you move between your own build and the `.pkg` from the release, the Mac asks for the permissions again.

On Windows, with the [.NET 10 SDK](https://dotnet.microsoft.com/download):

```powershell
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop\windows
powershell -ExecutionPolicy Bypass -File publicar.ps1
```

The `.exe` is left in the `pronto` folder.
</details>

## Using it

- **Name your Macs** under **Show options → General**. You can then type the name instead of the address.
- **Pin the app to the taskbar** and right-click it to see your recent Macs. One click connects, if the password is saved.
- **Turn remote access on or off** with the switch at the top of the app's menu on the Mac.

### Keyboard

| On Windows | On the Mac |
|---|---|
| Left `Ctrl` or `Windows` key | `⌘ Command` |
| Right `Ctrl` | `⌃ Control` |
| `Alt` | `⌥ Option` |
| `Alt+Tab` | Switch apps |
| `Win+Space` | Spotlight |
| `Win+Ctrl+Q` | Lock the Mac |
| `Ctrl+Alt+Enter` | Full screen on or off |

<details>
<summary><b>All the options</b></summary>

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
</details>

## Help

| Problem | Try |
|---|---|
| "The Mac did not answer" | See that both are on the same network or VPN, and that the app is in the Mac's menu bar |
| It stopped answering after an update or restart | Look for a keychain question on the Mac's screen and click **Always Allow** |
| The mouse does nothing | Allow the app under Accessibility, on the Mac |
| Asked for Screen Recording | Allow it, then quit and reopen the app on the Mac |
| "Too many attempts" | Five wrong passwords: wait five minutes |
| "Not the Mac you know" | The address belongs to another computer, or the Mac was reinstalled. Only in the second case, remove it under **General** and check the code again |

<details>
<summary><b>A Mac that nobody is near</b></summary>

- Keep it awake and have it start again after a power failure: `sudo pmset -a sleep 0 autorestart 1`.
- After a restart, the app opens only when the user session does. That takes **automatic login**, which macOS does not allow with **FileVault** on. Without FileVault the disk is not encrypted: decide what matters more to you.
- Keep a second way in, such as SSH.
</details>

<details>
<summary><b>Known limits</b></summary>

- One person at a time, on the account that is open on the Mac, and one display.
- The virtual display and the Mac's identity use macOS functions that Apple does not document. A future macOS may break them: without the first, the Mac's own resolution still works; without the second, the app accepts no connections until it is updated.
</details>

<details>
<summary><b>Log files</b></summary>

- Mac: `~/Library/Logs/Command Remote Desktop.log`, or `mac/registro.txt` if you built it yourself.
- Windows: `%LOCALAPPDATA%\CommandRemoteDesktop`.
</details>

<details>
<summary><b>Uninstall</b></summary>

On the Mac:

```bash
launchctl bootout gui/$UID/local.command-remote-desktop
rm ~/Library/LaunchAgents/local.command-remote-desktop.plist
sudo rm -r "/Applications/Command Remote Desktop.app"
```

If you built it yourself, the app is in `~/Applications`: delete it there, and the cloned folder too. On Windows, delete the `.exe` and the folder `%LOCALAPPDATA%\CommandRemoteDesktop`.
</details>

## How it works

The Mac app captures the screen with ScreenCaptureKit, compresses it with VideoToolbox and sends it over one TCP connection, encrypted with TLS, on port 25250. The Windows app decodes on the GPU with Media Foundation and draws with Direct3D 11. The cursor travels separately and is drawn locally, so it feels immediate.

## Contributing

Ideas, bug reports and pull requests are welcome, in English or Portuguese. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Not affiliated with Apple, Microsoft or Tailscale. Their names belong to their owners. The Windows app includes [components by others](THIRD-PARTY-NOTICES.txt), also under open licenses.
