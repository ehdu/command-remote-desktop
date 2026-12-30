// The menu bar menu: how the app is doing, the switch that turns access on and off, and the settings.
import AppKit

let APP_VERSION = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

enum AppState { case starting, keys, noNetwork, ready, connected, off }

/// The Dock icon: only if the person wants it. With it hidden, not even the settings window shows it: appearing once would be enough for macOS to keep it among the recent apps in the Dock.
/// The welcome screens are the exception, so they do not get lost behind the macOS Settings.
enum Dock {
    private static let key = "iconeFixoNoDock"
    static var hidden: Bool { get { !UserDefaults.standard.bool(forKey: key) } set { UserDefaults.standard.set(!newValue, forKey: key) } }
    static var welcome = false { didSet { apply() } }
    static func policy(welcome: Bool, hidden: Bool) -> NSApplication.ActivationPolicy { welcome || !hidden ? .regular : .accessory }
    static func apply() { NSApp.setActivationPolicy(policy(welcome: welcome, hidden: hidden)) }
}

/// The macOS switch turns grey in a window that is not active, and a menu never is. This one shows the accent colour whenever it is on.
final class Switch: NSControl {
    var isOn = true { didSet { if isOn != oldValue { animator().position = isOn ? 1 : 0 } } }
    /// 0 = off, 1 = on; in between, on its way.
    @objc dynamic var position: CGFloat = 1 { didSet { needsDisplay = true } }
    override static func defaultAnimation(forKey k: NSAnimatablePropertyKey) -> Any? {
        guard k == "position" else { return super.defaultAnimation(forKey: k) }
        let a = CABasicAnimation(); a.duration = 0.18; return a
    }
    override var intrinsicContentSize: NSSize { NSSize(width: 42, height: 24) }
    override func draw(_ r: NSRect) {
        let b = bounds, backdrop = NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2)
        NSColor.tertiaryLabelColor.setFill(); backdrop.fill()
        NSColor.controlAccentColor.withAlphaComponent(position).setFill(); backdrop.fill()
        let l = b.height - 4
        NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: 2 + (b.width - l - 4) * position, y: 2, width: l, height: l)).fill()
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {} // without this, mouseUp does not come here
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { performClick(nil) } }
    override func performClick(_ s: Any?) { isOn.toggle(); sendAction(action, to: target) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .switch }
    override func accessibilityValue() -> Any? { isOn ? 1 : 0 }
    override func accessibilityPerformPress() -> Bool { performClick(nil); return true }
}

/// The top of the menu: name, status and the remote access switch.
final class Heading: NSView {
    let statusText = NSTextField(labelWithString: ""), key = Switch()
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 290, height: 46))
        autoresizingMask = .width
        let name = NSTextField(labelWithString: "Command Remote Desktop")
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        statusText.font = .systemFont(ofSize: 11); statusText.lineBreakMode = .byTruncatingTail
        key.setAccessibilityLabel(Language.menu("Allow connections"))
        let texts = NSStackView(views: [name, statusText])
        texts.orientation = .vertical; texts.alignment = .leading; texts.spacing = 1
        for v in [texts, key] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            texts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), texts.centerYAnchor.constraint(equalTo: centerYAnchor),
            key.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), key.centerYAnchor.constraint(equalTo: centerYAnchor),
            texts.trailingAnchor.constraint(lessThanOrEqualTo: key.leadingAnchor, constant: -12)])
    }
    required init?(coder: NSCoder) { nil }
}

/// The shortcuts of the settings window. No Command+Q on purpose: there it would be easy to cut the remote access by accident.
func windowShortcuts() -> NSMenu {
    let m = NSMenu(), i = NSMenuItem(), s = NSMenu()
    s.addItem(withTitle: Language.menu("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    s.addItem(withTitle: Language.menu("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    i.submenu = s; m.addItem(i)
    return m
}

final class MacMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(), header = Heading()
    var onConfigure: () -> Void = {}, onQuit: () -> Void = {}, onSwitch: (Bool) -> Void = { _ in }
    var state = AppState.starting { didSet { sync() } }
    var enabled = true { didSet { sync() } }
    /// Replaceable in the tests.
    var permitted: () -> Bool = { CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() }

    override init() {
        super.init()
        menu.delegate = self
        let i = NSMenuItem(); i.view = header; menu.addItem(i)
        header.key.target = self; header.key.action = #selector(switchChanged)
        menu.addItem(.separator())
        menu.addItem(withTitle: Language.menuSettings, action: #selector(configure), keyEquivalent: ",").target = self
        menu.addItem(withTitle: Language.menu("Quit"), action: #selector(quit), keyEquivalent: "q").target = self
        sync()
    }

    func menuNeedsUpdate(_ m: NSMenu) { sync() } // the permissions may have changed since last time

    func sync() {
        let (text, attention): (String, Bool) = switch state {
        case .starting: ("Starting...", false)
        case .keys: ("Waiting for the Mac to unlock its keys...", true)
        case .connected: ("Connected", false)
        case .noNetwork: ("No network", true)
        case .off: ("Remote access is off", false)
        case .ready: permitted() ? ("Ready to connect", false) : ("Permissions still needed", true)
        }
        header.statusText.stringValue = Language.menu(text)
        header.statusText.textColor = attention ? .systemOrange : .secondaryLabelColor
        header.key.isOn = enabled
    }

    @objc private func switchChanged() { onSwitch(header.key.isOn) }
    @objc private func configure() { onConfigure() }
    @objc private func quit() { onQuit() }
}
