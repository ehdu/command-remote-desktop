# Building

[Back to the README](../README.md)

## Mac

You need a Mac with an Apple chip and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop/mac
bash install.sh
```

Keep the folder: updates are built from it, and it holds the certificate that makes macOS remember the permissions. When you move between your own build and the `.pkg` from a release, the Mac asks for the permissions again.

| Script | What it does |
|---|---|
| `install.sh` | Builds and installs in `~/Applications` |
| `build.sh` | Only builds, in `build.noindex` |
| `package.sh` | Creates the `.pkg` installer |
| `test.sh` | Runs the tests |

## Windows

You need the [.NET 10 SDK](https://dotnet.microsoft.com/download).

```powershell
git clone https://github.com/ehdu/command-remote-desktop.git
cd command-remote-desktop
powershell -ExecutionPolicy Bypass -File windows\publish.ps1
```

The `.exe` is left in the `dist` folder.

## Tests

- **Windows:** `dotnet test tests`. One test needs a real graphics card; to skip it, add `--filter "needs!=gpu"`.
- **Mac:** `bash mac/test.sh`. It builds a separate test copy that accepts any password and listens only on that Mac. Never distribute it.

GitHub runs both on every pull request, so you can contribute with only one of the two computers.
