# Security

[Português](docs/pt-BR/SECURITY.md)

## Found a problem?

Please do not open a public issue. [Report it in private](https://github.com/ehdu/command-remote-desktop/security/advisories/new), and say which version you use and how to reproduce it. Only the latest version gets fixes.

## What protects the connection

- Every connection is encrypted with TLS (1.2 or 1.3), using the operating systems' own libraries.
- Each Mac has its own certificate, created on it; the private key stays in the Mac's keychain. On the first connection you compare a code shown on the Mac. Windows then stores the certificate's full SHA-256 and **sends the password only to that Mac**. If the identity changes, it stops before sending anything.
- The Mac app listens on port 25250 and only serves private networks and VPN addresses, never public internet addresses. Even so, do not forward the port.
- Signing in needs the password of the user whose session is open. macOS checks it. Five wrong attempts from one address block that address for five minutes.

## Where the password goes

- On Windows it is saved only if you ask, encrypted by Windows (DPAPI) for your user on that computer.
- On the Mac it stays in memory while you are connected, to unlock the screen. It is never written to disk or to the log.

## What to keep in mind

- Anyone on the same network can reach the port and try to sign in. On shared networks, use a strong password.
- The first connection is the moment that depends on you: do not accept a code you did not see on the Mac.
- The black monitor does not disable the Mac's keyboard and mouse. Someone sitting there can still type.
- While you are disconnected, the Mac keeps a small, heavily blurred picture of your desktop in memory, shown while the next connection opens. It is sent only after the password is accepted.
- If the network drops, the Mac notices within about 8 seconds and then waits one minute, unlocked, for you to come back. Under Privacy you can make it lock at once.
- If you asked to lock the Mac on disconnect, it is also locked when the Mac app quits during a session. If the app crashes, the screen stays open until macOS reopens the app, normally within seconds, and the app then locks it.
- Once a day, the Windows app asks GitHub for the number of the latest version. Like any website, GitHub sees your IP address; nothing about you or your Macs is sent. You can turn it off under App.
- The virtual display, the immediate lock and the loading of the Mac's identity use private or undocumented macOS functions.
- The files do not have Apple's or Microsoft's signatures yet. Apple's will be added; it is on hold only because of its cost. Until then, download only from this repository's Releases page and compare the SHA-256.
