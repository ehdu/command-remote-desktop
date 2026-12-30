import AppKit
import ApplicationServices

/// Recognises the "Paste" of a Mac menu under the pointer, to fetch a large copy from Windows before the click counts.
enum PasteMenu {
    private static let words = ["colar", "paste", "pegar", "coller", "einsetzen", "incolla"]

    private static func text(_ e: AXUIElement, _ a: String) -> String {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? (v as? String ?? "") : ""
    }

    static func isPaste(caption: String, id: String, keyCode: String, modifiers: Int) -> Bool {
        if id.lowercased().hasPrefix("paste") { return true }
        if keyCode.uppercased() == "V" && modifiers == 0 { return true }
        let t = caption.lowercased()
        return words.contains { t == $0 || t.hasPrefix($0 + " ") }
    }

    static func element(_ p: CGPoint) -> AXUIElement? {
        let everything = AXUIElementCreateSystemWide(); var e: AXUIElement?
        AXUIElementSetMessagingTimeout(everything, 0.4)
        return AXUIElementCopyElementAtPosition(everything, Float(p.x), Float(p.y), &e) == .success ? e : nil
    }

    /// What is at a point of the screen, to know whether it is still the same spot when the copy arrives.
    struct Spot {
        var program: pid_t = 0, role = "", id = "", caption = "", window = ""
        var finder = false
        var element: AXUIElement?, ownerForm: AXUIElement?
        var isMenu: Bool { role.hasPrefix("AXMenu") }
    }
    static func spot(_ p: CGPoint) -> Spot? {
        guard let e = element(p) else { return nil }
        AXUIElementSetMessagingTimeout(e, 0.4)
        var l = Spot(); l.element = e
        AXUIElementGetPid(e, &l.program)
        l.finder = NSRunningApplication(processIdentifier: l.program)?.bundleIdentifier == "com.apple.finder"
        l.role = text(e, kAXRoleAttribute); l.id = text(e, kAXIdentifierAttribute); l.caption = text(e, kAXTitleAttribute)
        var j: CFTypeRef?
        if AXUIElementCopyAttributeValue(e, kAXWindowAttribute as CFString, &j) == .success, let w = j, CFGetTypeID(w) == AXUIElementGetTypeID() {
            l.ownerForm = (w as! AXUIElement); AXUIElementSetMessagingTimeout(l.ownerForm!, 0.4); l.window = text(l.ownerForm!, kAXTitleAttribute)
        }
        return l
    }
    /// Programs like Finder rebuild the window's elements while the copy comes: then being equal, in the same window, is enough. In Finder the title is the folder, and it must not have changed.
    static func same(_ a: Spot, _ b: Spot) -> Bool {
        func equal(_ x: AXUIElement?, _ y: AXUIElement?) -> Bool { if let x, let y { return CFEqual(x, y) }; return x == nil && y == nil }
        if a.isMenu || b.isMenu || a.program != b.program || a.finder && a.window != b.window { return false }
        if a.element != nil && equal(a.element, b.element) { return true }
        return a.role == b.role && a.id == b.id && a.caption == b.caption && a.window == b.window && equal(a.ownerForm, b.ownerForm)
    }

    static func isUnder(_ p: CGPoint) -> Bool {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.4) // a frozen program must not hold the mouse
        var found: AXUIElement?
        let r = AXUIElementCopyElementAtPosition(everything, Float(p.x), Float(p.y), &found)
        guard r == .success, var e = found else { log("click with a pending copy: no answer (\(r.rawValue))"); return false }
        for _ in 0..<4 {
            AXUIElementSetMessagingTimeout(e, 0.4)
            let role = text(e, kAXRoleAttribute)
            if role == kAXMenuItemRole {
                var m: CFTypeRef?
                AXUIElementCopyAttributeValue(e, kAXMenuItemCmdModifiersAttribute as CFString, &m)
                let id = text(e, kAXIdentifierAttribute)
                let yes = isPaste(caption: text(e, kAXTitleAttribute), id: id, keyCode: text(e, kAXMenuItemCmdCharAttribute), modifiers: (m as? Int) ?? -1)
                log("menu with a pending copy: paste=\(yes) id=\(id)")
                return yes
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, kAXParentAttribute as CFString, &parent) == .success, let q = parent, CFGetTypeID(q) == AXUIElementGetTypeID() else { return false }
            e = q as! AXUIElement
        }
        return false
    }
}
