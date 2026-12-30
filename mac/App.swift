// The menu bar app: puts together the server, the menu and the windows.
import AppKit

final class App: NSObject, NSApplicationDelegate {
    private let server = MacServer()
    private var item: NSStatusItem!
    private let menu = MacMenu()
    private var shuttingDown = false, signals: [DispatchSourceSignal] = []
    private let welcome = WelcomeWindow(), settings = SettingsWindow()
    /// Whoever is far away would lose access: the app only returns when someone opens it on the Mac or the Mac restarts.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        #if !TESTING
        if menu.state == .connected && !shuttingDown {
            let a = NSAlert()
            a.messageText = Language.menu("Quit and lose access to this Mac?")
            a.informativeText = Language.menu("The connection drops right away, and nobody can get in remotely until someone opens the app at this Mac. To just end the session, close the window on Windows.")
            a.addButton(withTitle: Language.menu("Cancel"))
            a.addButton(withTitle: Language.menu("Quit Anyway")).hasDestructiveAction = true
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        #endif
        return .terminateNow
    }
    private static let offKey = "acessoDesligado"
    /// The menu's switch. Stays as the person left it, even if the app or the Mac restarts.
    private func turnOn(_ yes: Bool) {
        if !yes && menu.state == .connected {
            menu.menu.cancelTracking()
            let a = NSAlert()
            a.messageText = Language.menu("Turn off remote access?")
            a.informativeText = Language.menu("Someone is connected. The session will end, and access can only be turned on again at this Mac.")
            a.addButton(withTitle: Language.menu("Cancel"))
            a.addButton(withTitle: Language.menu("Turn Off")).hasDestructiveAction = true
            DispatchQueue.main.async { [self] in // after the menu closes
                NSApp.activate(ignoringOtherApps: true)
                if a.runModal() == .alertSecondButtonReturn { apply(false) } else { menu.sync() }
            }
            return
        }
        apply(yes)
    }
    private func apply(_ yes: Bool) {
        UserDefaults.standard.set(!yes, forKey: Self.offKey)
        menu.enabled = yes
        server.allow(yes)
    }
    static func symbol(_ e: AppState) -> String {
        switch e {
        case .connected: "rectangle.fill.on.rectangle.fill"
        case .off: "rectangle.on.rectangle.slash"
        default: "rectangle.on.rectangle"
        }
    }
    /// With someone connected the icon is filled, and when off it is crossed out: visible without opening the menu.
    private func present(_ e: AppState) {
        menu.state = e
        item.button?.image = NSImage(systemSymbolName: Self.symbol(e), accessibilityDescription: "Command Remote Desktop")
    }

    private func onSignal(_ s: Int32, _ f: @escaping () -> Void) {
        signal(s, SIG_IGN)
        let o = DispatchSource.makeSignalSource(signal: s, queue: .main)
        o.setEventHandler(handler: f)
        o.resume()
        signals.append(o)
    }

    private func notifyQuit() {
        guard shuttingDown else { server.lockOnQuit(); return } // when restarting, the session ends anyway
        shuttingDown = false
        server.sayGoodbye() // no text: whoever asked for the restart already knows
    }

    /// Click on the Dock icon.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { configure(); return false }
    private func configure() { settings.open(menu.permitted() ? .connection : .settings) }

    func applicationWillTerminate(_ n: Notification) { notifyQuit() }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.onConfigure = { [unowned self] in configure() }
        menu.onSwitch = { [unowned self] yes in turnOn(yes) }
        menu.onQuit = { NSApp.terminate(nil) }
        Dock.apply()
        NSApp.mainMenu = windowShortcuts()
        item.menu = menu.menu
        present(.starting)
        #if !TESTING
        welcome.openIfNeeded()
        #endif
        log("screen=\(CGPreflightScreenCaptureAccess()) accessibility=\(AXIsProcessTrusted())")
        server.onChange = { e in DispatchQueue.main.async { self.present(e) } }
        #if !TESTING
        if UserDefaults.standard.bool(forKey: Self.offKey) { menu.enabled = false; server.allow(false) }
        #endif
        server.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [unowned self] _ in log("the Mac is going to shut down or restart"); shuttingDown = true }
        onSignal(SIGTERM) { [unowned self] in notifyQuit(); exit(1) }
        #if TESTING
        onSignal(SIGUSR1) { [unowned self] in shuttingDown = true }
        var openFile = true; onSignal(SIGINFO) { [unowned self] in openFile.toggle(); server.allow(openFile) }
        onSignal(SIGUSR2) { NSApp.terminate(nil) }
        #endif
    }
}
