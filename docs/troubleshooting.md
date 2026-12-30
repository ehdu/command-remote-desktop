# Troubleshooting

[Português](pt-BR/troubleshooting.md) · [Back to the README](../README.md)

| Problem | Try |
|---|---|
| "The Mac did not answer" | See that both are on the same network or VPN, and that the app is in the Mac's menu bar |
| It stopped answering after an update or restart | Look for a keychain question on the Mac's screen and click **Always Allow** |
| The mouse does nothing | Allow the app under Accessibility, on the Mac |
| Asked for Screen Recording | Allow it, then quit and reopen the app on the Mac |
| "Too many attempts" | Five wrong passwords: wait five minutes |
| "Not the Mac you know" | The address belongs to another computer, or the Mac was reinstalled. Only in the second case, remove it under **General** and check the code again |

Still stuck? [Ask in Discussions](https://github.com/ehdu/command-remote-desktop/discussions) or [report a bug](https://github.com/ehdu/command-remote-desktop/issues/new/choose).

## Known limits

- One person at a time, on the account that is open on the Mac, and one display.
- The virtual display and the Mac's identity use macOS functions that Apple does not document. A future macOS may break them: without the first, the Mac's own resolution still works; without the second, the app accepts no connections until it is updated.

## Log files

- Mac: `~/Library/Logs/Command Remote Desktop.log`, or `mac/registro.txt` if you built it yourself.
- Windows: `%LOCALAPPDATA%\CommandRemoteDesktop`.

Remove IP addresses and names before sharing a log.

## Why the warnings, and how to check the files

The files do not have Apple's and Microsoft's paid signatures yet. Apple's [will come](../ROADMAP.md#committed-the-apple-signature). Download only from this repository, and compare the SHA-256 with the one shown in the release:

```powershell
Get-FileHash "Command Remote Desktop Connection.exe"
```
```bash
shasum -a 256 "Command Remote Desktop.pkg"
```

The `.exe` also carries proof of the source code it was built from:

```bash
gh attestation verify "Command Remote Desktop Connection.exe" --repo ehdu/command-remote-desktop
```
