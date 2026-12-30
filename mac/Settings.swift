// The settings window, for after the installation. The first use stays in the welcome screens (Welcome.swift).
import SwiftUI

private func t(_ en: String) -> String { Language.menu(en) }

/// Name on the right, content on the left, as in the settings of macOS apps.
private struct Field<C: View>: View {
    let name: String
    @ViewBuilder let content: () -> C
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(t(name) + ":").fontWeight(.medium).multilineTextAlignment(.trailing).frame(width: 150, alignment: .trailing)
            VStack(alignment: .leading, spacing: 12, content: content).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A line with what is already right, or with the button that solves it.
private struct Item: View {
    let name: String, sentence: String, isRight: Bool, done: String, button: String
    var mandatory = false
    let action: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(isRight ? Color.green : mandatory ? .red : .gray).frame(width: 9, height: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) { Text(t(name)); if !sentence.isEmpty { Explanation(sentence) } }
            Spacer(minLength: 12)
            if isRight { Text(t(done)).foregroundStyle(.secondary) } else { Button(t(button), action: action) }
        }
    }
}

private struct Explanation: View {
    let text: String
    init(_ s: String) { text = s }
    var body: some View { Text(t(text)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private extension View {
    func page() -> some View { font(.system(size: 13)).padding(.horizontal, 32).padding(.vertical, 28).frame(width: 640) }
}

struct ConnectionTab: View {
    @ObservedObject var s: Status
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(t("On Windows, open Command Remote Desktop Connection and use:")).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Field(name: "Computer") {
                HStack(alignment: .firstTextBaseline) {
                    Text(s.address ?? t("No network")).font(.system(size: 15, weight: .semibold)).monospacedDigit().textSelection(.enabled)
                    Spacer()
                    if let ip = s.address { Button(t(s.copiedNow == ip ? "Copied" : "Copy")) { s.copyItems(ip) } }
                }
            }
            Field(name: "User name") { VStack(alignment: .leading, spacing: 3) { Text(NSUserName()).fontWeight(.semibold).textSelection(.enabled); Explanation("and this Mac's password") } }
            Field(name: "Code") {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) { Text(s.code ?? "...").font(.system(size: 13, weight: .semibold, design: .monospaced)).textSelection(.enabled); Explanation("compare it on the first connection") }
                    Spacer()
                    if let c = s.code { Button(t(s.copiedNow == c ? "Copied" : "Copy")) { s.copyItems(c) } }
                }
            }
        }.page()
    }
}

struct SettingsTab: View {
    @ObservedObject var s: Status
    var reopen: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Field(name: "Permissions") {
                Item(name: "Screen & System Audio Recording", sentence: "Shows the screen and plays the sound on your computer.", isRight: s.screen, done: "Allowed", button: "Allow", mandatory: true, action: s.allowScreen)
                if !s.screen && s.askedScreen {
                    HStack(alignment: .firstTextBaseline) { Explanation("Already turned on the screen switch? macOS only confirms it after the app reopens."); Spacer(); Button(t("Reopen"), action: reopen) }.padding(.leading, 17)
                }
                Item(name: "Accessibility", sentence: "Lets you use the mouse and keyboard remotely.", isRight: s.access, done: "Allowed", button: "Allow", mandatory: true, action: s.allowAccessibility)
            }
            Field(name: "Window") {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(t("Hide Dock icon"), isOn: $s.hideDock).toggleStyle(.checkbox)
                    Explanation("The app stays in the menu bar only.").padding(.leading, 20)
                }
            }
            Field(name: "With nobody nearby") {
                Item(name: "Tailscale", sentence: "Only needed to use the Mac away from home.", isRight: s.ip != nil, done: "Connected", button: "Open", action: s.openTailscale)
                Item(name: "Never sleep, and start up after a power failure", sentence: s.power ? "" : "The Mac asks for your password once.", isRight: s.power, done: "On", button: "Turn on", action: s.turnOnPower)
                Item(name: "Log in automatically at startup", sentence: s.login ? "" : s.vault ? "Turn off FileVault first. The disk will be less protected." : "Choose your account under \"Automatically log in as\".", isRight: s.login, done: "On", button: "Open Settings", action: s.openLoginItems)
            }
            Field(name: "Language") {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) { Text(["pt": "Português", "es": "Español"][Language.system] ?? "English"); Explanation("Follows the Mac's language.") }
                    Spacer()
                    Button(t("Change")) { Status.settings("com.apple.Localization-Settings.extension") }
                }
            }
        }.page()
    }
}

struct AboutTab: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            Text("Command Remote Desktop").font(.system(size: 20, weight: .bold))
            Text(t("Version") + " " + APP_VERSION).foregroundStyle(.secondary).textSelection(.enabled)
            Button(t("Show the log in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([LaunchService.installedLog]) }.padding(.top, 10)
            Explanation("What the app wrote down, to track down problems.")
        }.page()
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    enum Tab: Int, CaseIterable { case connection, settings, about }
    private var window: NSWindow?, statusText: Status?, tabs: NSTabViewController?

    func open(_ a: Tab) {
        if window == nil {
            let s = Status(.unattended) // at this stage it also rereads power and login
            let (j, c) = Self.build(s)
            j.delegate = self; j.center()
            (window, statusText, tabs) = (j, s, c)
            s.follow()
        }
        tabs?.selectedTabViewItemIndex = a.rawValue
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    static func build(_ s: Status) -> (NSWindow, NSTabViewController) {
        let c = NSTabViewController()
        c.tabStyle = .toolbar; c.canPropagateSelectedChildViewControllerTitle = false
        func by<V: View>(_ v: V, _ name: String, _ symbol: String) {
            let h = NSHostingController(rootView: v); h.sizingOptions = .preferredContentSize
            let i = NSTabViewItem(viewController: h); i.label = t(name); i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            c.addTabViewItem(i)
        }
        by(ConnectionTab(s: s), "Connection", "display")
        by(SettingsTab(s: s, reopen: { exit(1) /* the service reopens it */ }), "Settings", "slider.horizontal.3")
        by(AboutTab(), "About", "info.circle")
        let j = NSWindow(contentViewController: c)
        j.title = "Command Remote Desktop"; j.styleMask = [.titled, .closable, .miniaturizable]; j.toolbarStyle = .preference; j.isReleasedWhenClosed = false
        return (j, c)
    }

    func windowWillClose(_ n: Notification) {
        statusText?.stopAll()
        (window, statusText, tabs) = (nil, nil, nil)
    }
}
