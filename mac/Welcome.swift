// The welcome screens: they lead to each permission and to what makes the Mac come back by itself. The colours are the system's, light or dark.
import SwiftUI

/// What is already right on this Mac. Reads everything from the system; the screen changes by itself when something changes.
final class Status: ObservableObject {
    enum Stage: Int { case beginning, permissions, unattended, ready }
    /// Stored: when the screen is allowed, macOS closes and reopens the app, and it returns to the same point.
    @Published var stage: Stage { didSet { UserDefaults.standard.set(stage.rawValue, forKey: Self.key) } }
    @Published var screen = false
    @Published var access = false
    @Published var power = false
    @Published var login = false
    @Published var vault = false
    @Published var askedScreen = false
    @Published var copiedNow: String?
    func copyItems(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string); copiedNow = s }
    @Published var hideDock = Dock.hidden { didSet {
        Dock.hidden = hideDock; Dock.apply()
        let j = NSApp.keyWindow // when leaving the Dock, macOS may send the window to the back
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true); j?.makeKeyAndOrderFront(nil) }
    } }
    @Published var ip: String?      // on Tailscale
    @Published var address: String? // what to use on Windows
    @Published var code: String?
    static let key = "boasVindasEtapa"
    static var inProgress: Stage? { (UserDefaults.standard.object(forKey: key) as? Int).flatMap(Stage.init) }

    private var clock: Timer?, rounds = 0, reading = false

    init(_ e: Stage) { stage = e; reload() }
    func follow() {
        reload()
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.reload() }
    }
    func stopAll() { clock?.invalidate(); clock = nil }

    func reload() {
        func by<T: Equatable>(_ c: ReferenceWritableKeyPath<Status, T>, _ v: T) { if self[keyPath: c] != v { self[keyPath: c] = v } }
        by(\.screen, CGPreflightScreenCaptureAccess())
        by(\.access, AXIsProcessTrusted())
        by(\.ip, ipTailscale()); by(\.address, ip ?? ipLocal()); by(\.code, Identity.code)
        rounds += 1
        guard !reading, rounds == 1 || (stage == .unattended && rounds % 3 == 0) else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let e = Self.powerIsRight(Self.output("/usr/bin/pmset", "-g", "custom")), c = Self.output("/usr/bin/fdesetup", "status").contains("FileVault is On")
            let l = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.loginwindow.plist")?["autoLoginUser"] as? String == NSUserName()
            DispatchQueue.main.async { self?.reading = false; self?.power = e; self?.vault = c; self?.login = l && !c }
        }
    }

    /// On AC power: never sleep and, on Macs that have the option, restart when the power returns.
    static func powerIsRight(_ t: String) -> Bool {
        var onAC = false, sleeps = true, restarts: Bool?
        for l in t.split(separator: "\n") {
            if !l.hasPrefix(" ") { onAC = l.hasPrefix("AC Power"); continue }
            let p = l.split(separator: " ")
            guard onAC, p.count == 2 else { continue }
            if p[0] == "sleep" { sleeps = p[1] != "0" }
            if p[0] == "autorestart" { restarts = p[1] == "1" }
        }
        return !sleeps && restarts != false
    }
    static func output(_ exe: String, _ parts: String...) -> String {
        let p = Process(), c = Pipe()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = parts; p.standardOutput = c; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let d = c.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }

    // MARK: What the buttons do

    static func settings(_ location: String) { if let u = URL(string: "x-apple.systempreferences:" + location) { NSWorkspace.shared.open(u) } }
    /// The system's request puts the app in the list; then it opens the screen where the switch is.
    func allowScreen() {
        CGRequestScreenCaptureAccess(); askedScreen = true
        Self.settings("com.apple.preference.security?Privacy_ScreenCapture")
    }
    func allowAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        Self.settings("com.apple.preference.security?Privacy_Accessibility")
    }
    /// macOS itself asks for the administrator password; the app does not see it.
    func turnOnPower() {
        let request = Language.menu("Command Remote Desktop wants to keep the Mac from sleeping and start it up after a power failure.")
        NSAppleScript(source: "do shell script \"/usr/bin/pmset -c sleep 0 autorestart 1\" with prompt \"\(request)\" with administrator privileges")?.executeAndReturnError(nil)
        rounds = 2
    }
    func openLoginItems() { Self.settings(vault ? "com.apple.settings.PrivacySecurity.extension?FileVault" : "com.apple.Users-Groups-Settings.extension") }
    func openTailscale() {
        let app = URL(fileURLWithPath: "/Applications/Tailscale.app")
        if FileManager.default.fileExists(atPath: app.path) { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
        else { NSWorkspace.shared.open(URL(string: "https://tailscale.com/download/mac")!) }
    }
}

struct WelcomeView: View {
    @ObservedObject var s: Status
    var reopen: () -> Void = {}
    var complete: () -> Void = {}
    private func t(_ en: String) -> String { Language.menu(en) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: s.stage == .beginning || s.stage == .ready ? .center : .leading, spacing: 20) { core }
                .padding(.horizontal, 48).padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 12) { footer }.controlSize(.large).padding(.horizontal, 24).frame(height: 68)
        }
        .frame(width: 720, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var core: some View {
        switch s.stage {
        case .beginning:
            icon(128)
            caption("Welcome to Command Remote Desktop", "Use this Mac from anywhere, on Windows.\nJust two permissions to allow and you are done.", middle: true)
        case .permissions:
            caption("Required permissions", s.screen && s.access ? "All set here." : "Apple requires you to turn these on yourself. The button takes you straight to the right place.")
            group {
                line("display", "Screen & System Audio Recording", "Shows the screen and plays the sound on your computer.") {
                    if s.screen { done("Allowed") } else { button("Allow", strong: true, s.allowScreen) }
                }
                Divider()
                line("accessibility", "Accessibility", "Lets you use the mouse and keyboard remotely.") {
                    if s.access { done("Allowed") } else { button("Allow", strong: s.screen, s.allowAccessibility) }
                }
            }
            if !s.screen && s.askedScreen {
                hint("Already turned on the screen switch? macOS only confirms it after the app reopens. It comes back to this step.") { Button(t("Reopen"), action: reopen) }
            } else if !(s.screen && s.access) {
                hint("In System Settings, turn on Command Remote Desktop and come back here. If macOS asks to quit and reopen, accept.") { EmptyView() }
            }
        case .unattended:
            caption("Work with nobody nearby", "Optional, but this is what brings the Mac back by itself after a power cut.")
            group {
                line("network", "Tailscale", "Only needed to use the Mac away from home.") {
                    if s.ip != nil { done("Connected") } else { button("Open", s.openTailscale) }
                }
                Divider()
                line("bolt", "Never sleep, and start up after a power failure", "The Mac asks for your password once.") {
                    if s.power { done("On") } else { button("Turn on", s.turnOnPower) }
                }
                Divider()
                line("key", "Log in automatically at startup", s.vault ? "Turn off FileVault first. The disk will be less protected." : "Choose your account under \"Automatically log in as\".") {
                    if s.login { done("On") } else { button("Open Settings", s.openLoginItems) }
                }
            }
        case .ready:
            icon(80)
            caption("Ready to connect", "On Windows, open Command Remote Desktop Connection and use:", middle: true)
            group {
                chunk("Computer") {
                    Text(s.address ?? t("No network")).font(.system(size: 20, weight: .semibold)).monospacedDigit().textSelection(.enabled)
                    Spacer()
                    if let ip = s.address {
                        Button(t(s.copiedNow == ip ? "Copied" : "Copy")) { s.copyItems(ip) }.controlSize(.large)
                    }
                }
                Divider()
                chunk("User name") {
                    Text(NSUserName()).font(.system(size: 16, weight: .semibold)).textSelection(.enabled)
                    Spacer()
                    Text(t("and this Mac's password")).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Divider()
                chunk("Code") {
                    Text(s.code ?? "...").font(.system(size: 16, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                    Spacer()
                    Text(t("compare it on the first connection")).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var footer: some View {
        switch s.stage {
        case .beginning:
            Spacer(); advance("Get started", .permissions)
        case .permissions:
            goBack(.beginning); Spacer(); advance("Continue", .unattended).disabled(!(s.screen && s.access))
        case .unattended:
            goBack(.permissions); Spacer(); advance("Continue", .ready)
        case .ready:
            goBack(.unattended)
            Spacer()
            Text(t("It lives in the menu bar, at the top of the screen.")).font(.system(size: 13)).foregroundStyle(.secondary)
            Button(t("Done"), action: complete).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Pieces

    private func icon(_ l: CGFloat) -> some View { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: l, height: l).accessibilityHidden(true) }
    private func caption(_ a: String, _ b: String, middle: Bool = false) -> some View {
        VStack(alignment: middle ? .center : .leading, spacing: 8) {
            Text(t(a)).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(t(b)).font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(3).multilineTextAlignment(middle ? .center : .leading)
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func group<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0, content: c)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
    }
    private func line<C: View>(_ symbol: String, _ name: String, _ sentence: String, @ViewBuilder _ side: () -> C) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Color.accentColor).frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(t(name)).font(.system(size: 15, weight: .semibold))
                Text(t(sentence)).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            side()
        }.padding(.horizontal, 18).padding(.vertical, 14)
    }
    private func chunk<C: View>(_ name: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 16) { Text(t(name)).font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 96, alignment: .leading); c() }.padding(.horizontal, 18).frame(minHeight: 54)
    }
    private func done(_ n: String) -> some View { Label(t(n), systemImage: "checkmark.circle.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green) }
    @ViewBuilder private func button(_ n: String, strong: Bool = false, _ f: @escaping () -> Void) -> some View {
        if strong { Button(t(n), action: f).buttonStyle(.borderedProminent).controlSize(.large) } else { Button(t(n), action: f).buttonStyle(.bordered).controlSize(.large) }
    }
    private func hint<C: View>(_ n: String, @ViewBuilder _ side: () -> C) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(t(n)).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            side()
        }.padding(.horizontal, 16).padding(.vertical, 12).background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
    private func advance(_ n: String, _ e: Status.Stage) -> some View { Button(t(n)) { s.stage = e }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction) }
    private func goBack(_ e: Status.Stage) -> some View { Button(t("Back")) { s.stage = e } }
}

final class WelcomeWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?, statusText: Status?

    /// Opens if a permission is missing, or if the person stopped halfway. On a Mac already set up, it does not appear.
    func openIfNeeded() {
        if let e = Status.inProgress { open(e) } else if !CGPreflightScreenCaptureAccess() || !AXIsProcessTrusted() { open(.beginning) }
    }
    func open(_ e: Status.Stage) {
        if window == nil {
            let s = Status(e)
            let v = WelcomeView(s: s, reopen: { exit(1) /* the service reopens it */ }, complete: { [weak self] in self?.window?.close() })
            let j = NSWindow(contentViewController: NSHostingController(rootView: v))
            j.title = "Command Remote Desktop"; j.styleMask = [.titled, .closable, .miniaturizable]; j.titlebarAppearsTransparent = true
            j.isReleasedWhenClosed = false; j.delegate = self; j.center()
            (window, statusText) = (j, s)
            s.follow()
            Dock.welcome = true // meanwhile it stays in the Dock, so it does not get lost behind Settings
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) {
        // With the permissions given, it is finished. Without them, it returns to this point next time.
        if CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() { UserDefaults.standard.removeObject(forKey: Status.key) }
        statusText?.stopAll()
        (window, statusText) = (nil, nil)
        Dock.welcome = false
    }
}
