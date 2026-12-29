import AppKit
import ApplicationServices

/// Reconhece o "Colar" de um menu do Mac debaixo do ponteiro, para buscar no Windows uma copia grande antes de o clique valer.
enum MenuColar {
    private static let palavras = ["colar", "paste", "pegar", "coller", "einsetzen", "incolla"]

    private static func texto(_ e: AXUIElement, _ a: String) -> String {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? (v as? String ?? "") : ""
    }

    static func ehColar(titulo: String, id: String, tecla: String, modificadores: Int) -> Bool {
        if id.lowercased().hasPrefix("paste") { return true }
        if tecla.uppercased() == "V" && modificadores == 0 { return true }
        let t = titulo.lowercased()
        return palavras.contains { t == $0 || t.hasPrefix($0 + " ") }
    }

    static func elemento(_ p: CGPoint) -> AXUIElement? {
        let tudo = AXUIElementCreateSystemWide(); var e: AXUIElement?
        AXUIElementSetMessagingTimeout(tudo, 0.4)
        return AXUIElementCopyElementAtPosition(tudo, Float(p.x), Float(p.y), &e) == .success ? e : nil
    }

    static func sob(_ p: CGPoint) -> Bool {
        let tudo = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(tudo, 0.4) // um programa travado nao pode segurar o mouse
        var achado: AXUIElement?
        let r = AXUIElementCopyElementAtPosition(tudo, Float(p.x), Float(p.y), &achado)
        guard r == .success, var e = achado else { log("clique com copia a espera: sem resposta (\(r.rawValue))"); return false }
        for _ in 0..<4 {
            AXUIElementSetMessagingTimeout(e, 0.4)
            let papel = texto(e, kAXRoleAttribute)
            if papel == kAXMenuItemRole {
                var m: CFTypeRef?
                AXUIElementCopyAttributeValue(e, kAXMenuItemCmdModifiersAttribute as CFString, &m)
                let id = texto(e, kAXIdentifierAttribute)
                let sim = ehColar(titulo: texto(e, kAXTitleAttribute), id: id, tecla: texto(e, kAXMenuItemCmdCharAttribute), modificadores: (m as? Int) ?? -1)
                log("menu com copia a espera: colar=\(sim) id=\(id)")
                return sim
            }
            var pai: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, kAXParentAttribute as CFString, &pai) == .success, let q = pai, CFGetTypeID(q) == AXUIElementGetTypeID() else { return false }
            e = q as! AXUIElement
        }
        return false
    }
}
