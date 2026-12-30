# How it works

[Back to the README](../README.md)

Two programs talk directly, over one TCP connection encrypted with TLS, on port 25250.

```mermaid
flowchart LR
    subgraph Mac
        C["Capture<br/>ScreenCaptureKit"] --> E["Compress HEVC<br/>VideoToolbox"]
        I["Mouse and keyboard<br/>CGEvent"]
    end
    subgraph Windows
        D["Decode on the GPU<br/>Media Foundation"] --> S["Draw<br/>Direct3D 11"]
        K["Mouse and keyboard hook"]
    end
    E -->|"picture, sound, cursor"| D
    K -->|"input"| I
    Mac <-->|"clipboard and files"| Windows
```

The cursor travels separately and is drawn on Windows, so it feels immediate.

## Where things are

| Subject | Mac (`mac/`, Swift) | Windows (`windows/`, C#) |
|---|---|---|
| Start | `main.swift`, `App.swift` | `Program.cs` |
| Connection and sign-in | `MacServer.swift` | `Connection.cs`, `LoginWindow.cs` |
| Messages and version | `Protocol.swift` | `Connection.cs` |
| Identity of the Mac | `Identity.swift` | `CodeWindow.cs` |
| Video | `Video.swift`, `VirtualDisplay.m` | `Video.cs` |
| Adapting to the network | `Pacing.swift`, `SendQueue.swift` | `NetworkQuality.cs`, `SendQueue.cs` |
| Mouse and keyboard | `Input.swift`, `Letters.swift` | `KeyboardHook.cs` |
| Clipboard and files | `FileTransfers.swift`, `ClipboardImages.swift`, `PasteMenu.swift` | `FileTransfer.cs`, `PasteFiles.cs`, `ClipboardImages.cs` |
| Locking and black monitor | `Privacy.swift` | |
| Screens and menus | `Menu.swift`, `Settings.swift`, `Welcome.swift` | `LoginWindow.cs`, `SessionBar.cs`, `Controls.cs` |
| Translations | `Language.swift` | `Language.cs` |

## Messages

Each one is `[type: 1 byte][size: 4 bytes, big-endian][content]`. The types are in `Msg`, with the same numbers on both sides.

- A new message that the other side can ignore needs nothing else.
- When an existing message changes format, raise `ProtocolVersion.current` (`Current` on Windows) on both sides.
- Raise the minimum only when the old version can no longer be served.

## Names that must not change

The project started in Portuguese. Some names were already saved on people's computers, or are sent between the two sides, and stay as they were:

- the fields of `config.json` on Windows, such as `Maquinas` and `Senha`;
- the fields of the sign-in and file messages, such as `usuario` and `itens`;
- the Mac's keychain item, preferences and signing files (`assinatura.*`);
- the log and backup files, such as `registro.txt`.

In the code they have English names, with the original in quotes beside them. Tests fail if one of the saved or sent field names changes.

## Translations

The code uses the English text, as in `T("Connect")`, and `Language.cs` and `Language.swift` hold the Portuguese and Spanish versions.
