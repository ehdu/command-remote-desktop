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
| To build | Xcode Command Line Tools | [.NET 10 SDK](https://dotnet.microsoft.com/download) |
| Tested on | macOS 27, Mac mini M4 and M6 | Windows 11 |

The PC needs a GPU that decodes HEVC. Most from the last ten years do; some also need the *HEVC Video Extensions* from the Microsoft Store.

## Install

Check whether there are ready-made files under [Releases](https://github.com/ehdu/command-remote-desktop/releases). If there are, follow the box below; if not, or if you prefer, build each side once, as in steps 1 and 2.

<details>
<summary><b>With the ready-made files</b>: the warnings you will see and what to do</summary>

The files do not have Apple's and Microsoft's paid signatures yet. Apple's [will come](ROADMAP.md#committed-the-apple-signature); for now, the project cannot pay for it. Until then, both systems warn you the first time. Download only from this repository's Releases page.

**On the Mac**, sitting in front of it:
1. Open the `.pkg`. macOS says it could not verify the file: close the warning.
2. Go to **System Settings → Privacy & Security**, scroll to the end and click **Open Anyway**.
3. Follow the installer. At the end the app opens and takes you to the permissions.
4. If macOS asks whether the app can use a key in your keychain, type your Mac password and click **Always Allow**, not **Allow**.

**When updating**, end the remote connection and sit at the Mac: that question can come back with each version, and nobody can connect until it is answered.

**On Windows:**
1. Open the `.exe`. If "Windows protected your PC" appears, click **More info → Run anyway**.

**To check a file**, compare its SHA-256 with the one published in the release:

```powershell
Get-FileHash "Command Remote Desktop Connection.exe"
```
```bash
shasum -a 256 "Command Remote Desktop.pkg"
```

If you were using a copy you built yourself, the Mac asks for the permissions again when you move to the `.pkg`, because the signature is different.
</details>

### 1. On the Mac

```bash
xcode-select --install        # only if you don't have the tools yet
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop/mac
bash instalar.sh
```

Command Remote Desktop opens and takes you to each permission, in **System Settings → Privacy & Security**:

1. **Screen & System Audio Recording**, to show the screen and play the sound
2. **Accessibility**, to use the mouse and keyboard

If macOS asks to quit and reopen the app, accept. If it asks whether the app can use a key in your keychain, click **Always Allow**; this can come back with each update, so update while sitting at the Mac.

Keep the cloned folder: the app writes its log there and updates are built from it. The installer creates a local certificate in that folder, so macOS keeps the permissions when you update.

**Prefer an installer?** Run `bash empacotar.sh` instead of `instalar.sh`. It creates `build.noindex/Command Remote Desktop.pkg`, which puts the app in Applications and opens the same screens. The package does not have Apple's paid signature: the first time, allow it in **Privacy & Security**. Install it in front of the Mac; while someone is connected remotely, the installer does not continue.

### 2. On Windows

```powershell
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop\windows
powershell -ExecutionPolicy Bypass -File publicar.ps1
```

Open `Command Remote Desktop Connection.exe`, inside `pronto`. It is one file, so you can copy it anywhere. The app is unsigned: Windows may warn you the first time you open a copy that came from another computer.

### 3. Connect

1. On the Mac, click the app's icon in the menu bar, then **Settings**. The **Connection** tab shows the address and **this Mac's code**. The switch at the top of the menu turns remote access on and off.
2. On Windows, type that address and your **Mac user name and password**.
3. Click **Connect**. The first time, compare the code on screen with the Mac's and continue only if they match.

To use the Mac away from home, use Tailscale or another VPN. Do not forward the port on your router: the app refuses anyone coming straight from the internet.

So you don't have to remember addresses, open **Show options → Display** and name the Mac. The name appears next to the address and in the window title, and you can also type it instead of the address.

With the app pinned to the taskbar, right-click it to see your recent Macs. One click connects, if the password is saved.

## Keyboard

| On Windows | On the Mac |
|---|---|
| Left `Ctrl` | `⌘ Command` |
| `Windows` key | `⌘ Command` |
| Right `Ctrl` | `⌃ Control` |
| `Alt` | `⌥ Option` |
| `Alt+Tab` | Switch apps (`⌘Tab`) |
| `Ctrl+Tab` | Next tab |
| `Win+Space` | Spotlight |
| `Win+Ctrl+Q` | Lock the Mac |
| `Ctrl+Alt+Enter` | Full screen on or off (handled by the app) |

## Settings

| Tab | Option | What it does |
|---|---|---|
| General | Name of this Mac | Shown next to the address and in the window title |
| | Remove this computer | Deletes the saved address, password and options of that Mac from the PC |
| Display | Resolution | Size of the Mac's desktop, or "keep the one the Mac uses" |
| | Scale | Makes the Mac's text, menus and windows larger while staying sharp. Defaults to your Windows scale |
| | Open in full screen | Start in full screen; the maximize button then goes back to it |
| | Quality | Automatic (follows your connection, 2 to 80 Mbps), best quality (80 Mbps), balanced (25) or data saver (6) |
| Local Resources | Key combinations | Where Windows key combinations go |
| | Clipboard | Share copied text, pictures and files |
| | Mac sound | Play the Mac's sound on the PC |
| Privacy | Lock when I disconnect | Closing the window locks the Mac at once. If the network drops, it can lock at once too, or wait 1 or 5 minutes for you to come back. "Never lock" turns it off |
| | Black out the Mac's monitor | Keep it black while you use the Mac |
| App | App theme | Same as Windows, light or dark |
| | Tell me about new versions | Asks GitHub once a day and shows a link. Installs nothing |

## Using a Mac that nobody is near

- Turn off automatic sleep on the Mac and have it start again after a power failure: `sudo pmset -a sleep 0 autorestart 1`.
- After a restart the app starts only when the user session opens. That requires **automatic login**, which macOS does not allow while **FileVault** is on. Turning FileVault off means the disk is no longer encrypted, so decide what matters more to you.
- Keep a second way in, such as SSH, until you trust the setup.

## Troubleshooting

| Problem | Try |
|---|---|
| "The Mac did not answer" | Check that both are on the same network, or on Tailscale, and that Command Remote Desktop is in the Mac's menu bar |
| You see the screen but the mouse does nothing | Allow Command Remote Desktop in Accessibility |
| Asked for Screen Recording | Allow it, then quit and reopen Command Remote Desktop |
| After updating or restarting the app, the Mac does not answer | See whether a keychain question is open on the Mac's screen and click **Always Allow** |
| "Too many attempts" | That was five wrong passwords: wait five minutes |
| "Not the Mac you know" | The address now belongs to another computer, or the Mac was reinstalled. Only in the second case, remove the computer under **General** and check the code again |
| Something else | Logs: `mac/registro.txt` on the Mac (with the installer, `~/Library/Logs/Command Remote Desktop.log`), `%LOCALAPPDATA%\CommandRemoteDesktop` on Windows |

## Known limits

- One person at a time, on the account that is open on the Mac
- One display
- The virtual display uses a private macOS API, so a future macOS may break it. You can still use the Mac's own resolution
- The Mac's identity also depends on an undocumented macOS function. If it goes away, the app accepts no connections until it is updated: have a second way in before updating macOS

## Uninstall

On the Mac:

```bash
launchctl bootout gui/$UID/local.command-remote-desktop
rm ~/Library/LaunchAgents/local.command-remote-desktop.plist
rm -r ~/Applications/"Command Remote Desktop.app"   # with the installer: sudo rm -r "/Applications/Command Remote Desktop.app"
```

Then delete the cloned folder. On Windows, delete the `.exe` and `%LOCALAPPDATA%\CommandRemoteDesktop`.

## How it works

The Mac app captures the screen with ScreenCaptureKit, compresses it with VideoToolbox and sends it over one TCP connection, encrypted with TLS, on port 25250. The Windows app decodes on the GPU with Media Foundation and draws with Direct3D 11. The cursor travels separately and is drawn locally, so it feels immediate.

## Contributing

Ideas, bug reports and pull requests are welcome, in English or Portuguese. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Not affiliated with Apple, Microsoft or Tailscale. Their names belong to their owners. The Windows app includes [components by others](THIRD-PARTY-NOTICES.txt), also under open licenses.
