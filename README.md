<div align="center">
<img src="docs/icon.png" width="112" alt="">

# Command Remote Desktop

**Control your Mac from Windows. Fast, encrypted, no account, no cloud.**

<a href="https://github.com/ehdu/command-remote-desktop/releases/latest"><img src="https://img.shields.io/github/v/release/ehdu/command-remote-desktop?label=version&color=0a63c9" alt="Latest version"></a>
<a href="https://github.com/ehdu/command-remote-desktop/actions/workflows/ci.yml"><img src="https://github.com/ehdu/command-remote-desktop/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-0a63c9" alt="MIT"></a>

### [Download for Mac and Windows](https://github.com/ehdu/command-remote-desktop/releases/latest)

[Português](README.pt-BR.md) · [Install](#install) · [Guide](docs/guide.md) · [Troubleshooting](docs/troubleshooting.md) · [Roadmap](ROADMAP.md)

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/en/login-dark.png"><img src="docs/en/login.png" width="438" alt="Connection window: computer, user, password"></picture>
</div>

A small app on the **Mac** you want to reach, and a single `.exe` on the **Windows** PC in front of you. They talk directly, on your home network or over a VPN of yours such as [Tailscale](https://tailscale.com).

> **Early stage:** tested on few machines. [Tell us how it went on yours](https://github.com/ehdu/command-remote-desktop/discussions).

## Why use it

- **Sharp and smooth.** Hardware HEVC video, up to 60 fps, at the resolution of your screen, with sound.
- **Feels like Windows.** `Ctrl+C` is `⌘C`, `Alt+Tab` switches Mac apps, and accents work even with different keyboards.
- **Copy and paste** text, pictures and files, both ways.
- **Private.** Encrypted, with the Mac's identity checked before your password is sent. The Mac's monitor goes black while you work, and it locks when you leave.
- **Simple.** No account, no server. It reconnects by itself and remembers your Macs.
- In English, Portuguese and Spanish, in light and dark themes.

## Requirements

| | Mac (the computer you reach) | Windows (the one you use) |
|---|---|---|
| System | macOS 14 or later, Apple silicon | Windows 10 or 11, 64-bit |
| Network | The same network, or a VPN such as Tailscale | The same |
| Tested on | macOS 27, Mac mini M4 and M6 | Windows 11 |

The PC needs a GPU that decodes HEVC. Most from the last ten years do; some also need the *HEVC Video Extensions* from the Microsoft Store.

## Install

Download the `.pkg` and the `.exe` from the [latest release](https://github.com/ehdu/command-remote-desktop/releases/latest).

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

The warnings appear because the files do not have Apple's and Microsoft's paid signatures yet. [Why, and how to check the files](docs/troubleshooting.md#why-the-warnings-and-how-to-check-the-files).

## Learn more

| For everyone | For developers |
|---|---|
| [Guide: keyboard and options](docs/guide.md) | [How it works](docs/architecture.md) |
| [Troubleshooting](docs/troubleshooting.md) | [Building](docs/building.md) |
| [Security](SECURITY.md) | [Contributing](CONTRIBUTING.md) |
| [Changelog](CHANGELOG.md) | [Good first issues](https://github.com/ehdu/command-remote-desktop/labels/good%20first%20issue) |

## Contributing

Bug reports, translations, tests on other computers and code are all welcome, in English or Portuguese. [See how to start](CONTRIBUTING.md).

If the app is useful to you, a ⭐ helps other people find it.

## License

[MIT](LICENSE). Not affiliated with Apple, Microsoft or Tailscale. Their names belong to their owners. The Windows app includes [components by others](THIRD-PARTY-NOTICES.txt), also under open licenses.
