# Roadmap

[Português](ROADMAP.pt-BR.md)

An order of intent, not a promise of dates. Have an opinion? Open an issue.

## Next
- [ ] First ready-made downloads: the `.exe` and the `.pkg`, each with its SHA-256
- [ ] Resolution that follows the window when you resize it
- [ ] **Two displays**, each on its own monitor or in its own window

## Later
- [ ] Compressed sound, to use less data
- [ ] Drag files into the window
- [ ] Better behaviour on weak mobile networks
- [ ] Two people on the same Mac, each in their own account (needs research: macOS may not allow capture and input in a background session)
- [ ] Wake a sleeping Mac
- [ ] More languages
- [ ] Signed Windows app, through a free programme for open source
- [ ] Installation with `winget`, and proof of where each download was built, once the repository is public
- [ ] Automatic updates, after the signatures

## Committed: the Apple signature
- [ ] Mac app and installer **signed and notarized by Apple**

This will be done. It is not done now for one reason only: cost. Apple charges US$99 a year, and the project cannot pay for it at the moment. There is no date yet. Until then, macOS warns you the first time you open the installer, and it may ask for the keychain permission again after an update.

## Not planned
- Intel Macs: only Macs with an Apple chip are supported
- Microphone from the PC to the Mac

## Done
- [x] The Windows app tells you when there is a new version
- [x] The Mac is locked even if its app quits or crashes during a session
- [x] The list of Macs survives a damaged file, and video comes back after the graphics card resets
- [x] Automatic tests on both sides, a single version number and a warning when one side is too old
- [x] Encrypted connection, with the Mac's identity checked before the password
- [x] English, Portuguese and Spanish interface, following the system language
- [x] Windows 11 look, with light and dark themes
- [x] A name for each Mac, instead of only its IP
- [x] Mac installer that guides you through the permissions, light and dark
- [x] Copy and paste pictures, not only text and files
- [x] Scale: the Mac's text, menus and windows as large as on your Windows

## The big idea: one tool, your own network

Today you need two things: **Tailscale** to join the computers and **Command Remote Desktop** to see the screen. The long-term goal is a single tool that does both, on a server you control, and that reaches **Windows** computers as well as Macs.

```mermaid
flowchart TB
    S["Your server<br/>who belongs to the network"]
    A["PC or Mac<br/>in front of you"]
    M["Mac"]
    W["Windows PC"]
    S -.-> A
    S -.-> M
    S -.-> W
    A <==>|"screen, sound, files<br/>direct and encrypted"| M
    A <==> W
```

You would install one app, sign in to your own server and see the list of your computers. Click one and its screen opens.

**We would not invent a VPN.** The pieces exist and are open source:

- [Headscale](https://github.com/juanfont/headscale) is a community server that takes the place of Tailscale's coordination server. It targets personal use and small organisations.
- [libtailscale](https://github.com/tailscale/libtailscale) puts a Tailscale node inside another program, so users would not need a separate app.

**Steps**
1. [ ] Document and test Command Remote Desktop on a Headscale network. This may need no code at all.
2. [ ] Show the computers of your network in the app, online or offline, instead of typing an IP.
3. [ ] A Windows host, so the app can also reach Windows PCs.
4. [ ] Try the network inside the app and measure whether it stays as fast.
5. [ ] A server package that is simple to install, with the list of computers and who may reach each one.

**What makes it hard**
- The server must be reachable from the internet, normally a small cloud machine with HTTPS. Many home connections cannot host it.
- When two computers cannot connect directly, traffic goes through a relay. Someone has to run it and pay for its bandwidth.
- Whoever runs the server is responsible for its security and updates.
- For Windows, Microsoft's own Remote Desktop is already very good. Our gain there would be one simple tool for both systems, and Windows Home editions, which cannot be reached by it.

Using plain Tailscale will remain possible.
