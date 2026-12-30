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

    /// O que ha num ponto da tela, para saber se ainda e o mesmo lugar quando a copia chegar.
    struct Lugar {
        var programa: pid_t = 0, papel = "", id = "", titulo = "", janela = ""
        var finder = false
        var elemento: AXUIElement?, dona: AXUIElement?
        var ehMenu: Bool { papel.hasPrefix("AXMenu") }
    }
    static func lugar(_ p: CGPoint) -> Lugar? {
        guard let e = elemento(p) else { return nil }
        AXUIElementSetMessagingTimeout(e, 0.4)
        var l = Lugar(); l.elemento = e
        AXUIElementGetPid(e, &l.programa)
        l.finder = NSRunningApplication(processIdentifier: l.programa)?.bundleIdentifier == "com.apple.finder"
        l.papel = texto(e, kAXRoleAttribute); l.id = texto(e, kAXIdentifierAttribute); l.titulo = texto(e, kAXTitleAttribute)
        var j: CFTypeRef?
        if AXUIElementCopyAttributeValue(e, kAXWindowAttribute as CFString, &j) == .success, let w = j, CFGetTypeID(w) == AXUIElementGetTypeID() {
            l.dona = (w as! AXUIElement); AXUIElementSetMessagingTimeout(l.dona!, 0.4); l.janela = texto(l.dona!, kAXTitleAttribute)
        }
        return l
    }
    /// Programas como o Finder refazem os elementos da janela enquanto a copia vem: ai vale ser igual, na mesma janela. No Finder o titulo e a pasta, e ela nao pode ter mudado.
    static func mesmo(_ a: Lugar, _ b: Lugar) -> Bool {
        func igual(_ x: AXUIElement?, _ y: AXUIElement?) -> Bool { if let x, let y { return CFEqual(x, y) }; return x == nil && y == nil }
        if a.ehMenu || b.ehMenu || a.programa != b.programa || a.finder && a.janela != b.janela { return false }
        if a.elemento != nil && igual(a.elemento, b.elemento) { return true }
        return a.papel == b.papel && a.id == b.id && a.titulo == b.titulo && a.janela == b.janela && igual(a.dona, b.dona)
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
