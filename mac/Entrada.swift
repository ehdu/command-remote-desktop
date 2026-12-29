// Mouse e teclado que vem do Windows.
import AppKit
import Carbon
import IOKit.hidsystem

final class Entrada {
    private let fonte = CGEventSource(stateID: .hidSystemState)
    private var pos = CGPoint.zero
    private var botoes = Set<UInt8>()
    private var teclas = Set<UInt16>()
    private var trocadas: [UInt16: UInt16] = [:] // tecla do Windows -> tecla do Mac que escreveu a letra
    var letras = Letras()
    var tipoTeclado: UInt32 { UInt32(fonte?.keyboardType ?? 0) }
    /// So para o teste: recebe os eventos em vez de manda-los ao sistema.
    var desvio: ((CGEvent) -> Void)?
    private var ultimoClique = (quando: 0.0, onde: CGPoint.zero, botao: UInt8(0), vezes: Int64(0))

    private static let modificadores: [UInt16: CGEventFlags] = [
        55: .maskCommand, 54: .maskCommand, 56: .maskShift, 60: .maskShift,
        58: .maskAlternate, 61: .maskAlternate, 59: .maskControl, 62: .maskControl,
    ]
    private static let todos: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
    /// Marca de qual lado (esquerdo ou direito) cada modificador foi apertado.
    static let lados: [UInt16: UInt64] = [59: 0x1, 56: 0x2, 60: 0x4, 55: 0x8, 54: 0x10, 58: 0x20, 61: 0x40, 62: 0x2000]
    /// Fonte separada do estado do Mac: diz as marcas que a tecla tem de fabrica (seta e F1 levam a do Globo).
    private let limpa = CGEventSource(stateID: .privateState)
    private static let deFabrica: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]
    private var flags: CGEventFlags {
        teclas.reduce(into: CGEventFlags()) { f, t in if let m = Self.modificadores[t] { f.insert(m) } }
    }

    private func ponto(_ x: UInt16, _ y: UInt16) -> CGPoint {
        let r = CGDisplayBounds(CGMainDisplayID())
        return CGPoint(x: r.minX + CGFloat(x) / 65535 * (r.width - 1), y: r.minY + CGFloat(y) / 65535 * (r.height - 1))
    }

    private func enviar(_ e: CGEvent?) {
        guard let e else { return }
        // O evento nasce com o que o Mac acha que esta apertado. Uma tecla Globo (fn) presa ali faria "A" virar atalho do Dock.
        var f = e.flags.subtracting(Self.todos).subtracting(Self.deFabrica)
        f = CGEventFlags(rawValue: f.rawValue & ~Self.lados.values.reduce(0, |))
        if [.keyDown, .keyUp].contains(e.type),
           let n = CGEvent(keyboardEventSource: limpa, virtualKey: UInt16(e.getIntegerValueField(.keyboardEventKeycode)), keyDown: true) {
            f.formUnion(n.flags.intersection(Self.deFabrica))
        }
        f = CGEventFlags(rawValue: teclas.reduce(f.rawValue) { $0 | (Self.lados[$1] ?? 0) })
        e.flags = f.union(flags)
        if caps { e.flags.insert(.maskAlphaShift) } else { e.flags.remove(.maskAlphaShift) }
        if let desvio { desvio(e) } else { e.post(tap: .cghidEventTap) }
    }

    func mover(_ x: UInt16, _ y: UInt16) {
        let novo = ponto(x, y)
        let tipo: CGEventType = botoes.contains(0) ? .leftMouseDragged : botoes.contains(1) ? .rightMouseDragged
            : botoes.contains(2) ? .otherMouseDragged : .mouseMoved
        let b: CGMouseButton = botoes.contains(0) ? .left : botoes.contains(1) ? .right : botoes.contains(2) ? .center : .left
        let e = CGEvent(mouseEventSource: fonte, mouseType: tipo, mouseCursorPosition: novo, mouseButton: b)
        e?.setIntegerValueField(.mouseEventDeltaX, value: Int64(novo.x - pos.x))
        e?.setIntegerValueField(.mouseEventDeltaY, value: Int64(novo.y - pos.y))
        pos = novo
        enviar(e)
    }

    var ponteiro: CGPoint { pos }
    var apertando: Bool { !botoes.isEmpty }
    func toque(_ codigo: CGKeyCode, _ m: CGEventFlags = []) {
        for d in [true, false] { let e = CGEvent(keyboardEventSource: fonte, virtualKey: codigo, keyDown: d); e?.flags = m; enviar(e) }
    }
    func colar() { toque(9, .maskCommand) }
    /// Volta ao ponto de um clique que ficou segurado.
    func voltar(a p: CGPoint) { pos = p; enviar(CGEvent(mouseEventSource: fonte, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)) }

    func botao(_ b: UInt8, _ apertou: Bool) {
        guard b < 5 else { return } // 3 e 4 sao os laterais: vao puros, e o macOS aplica o que estiver configurado nos Ajustes
        if apertou { botoes.insert(b) } else { guard botoes.remove(b) != nil else { return } }
        if apertou {
            let agora = ProcessInfo.processInfo.systemUptime
            let perto = hypot(pos.x - ultimoClique.onde.x, pos.y - ultimoClique.onde.y) < 5
            let seguido = b == ultimoClique.botao && perto && agora - ultimoClique.quando < NSEvent.doubleClickInterval
            ultimoClique = (agora, pos, b, seguido ? ultimoClique.vezes + 1 : 1)
        }
        let tipos: [(CGEventType, CGEventType, CGMouseButton)] = [
            (.leftMouseDown, .leftMouseUp, .left), (.rightMouseDown, .rightMouseUp, .right), (.otherMouseDown, .otherMouseUp, .center),
        ]
        let t = tipos[min(Int(b), 2)]
        let e = CGEvent(mouseEventSource: fonte, mouseType: apertou ? t.0 : t.1, mouseCursorPosition: pos, mouseButton: t.2)
        if b > 2 { e?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(b)) }
        e?.setIntegerValueField(.mouseEventClickState, value: ultimoClique.vezes)
        enviar(e)
    }

    func roda(_ dx: Int16, _ dy: Int16) {
        enviar(CGEvent(scrollWheelEvent2Source: fonte, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0))
    }

    private var caps = false
    private lazy var hid: io_connect_t = {
        var c: io_connect_t = 0
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        IOServiceOpen(s, mach_task_self_, UInt32(kIOHIDParamConnectType), &c)
        IOObjectRelease(s)
        return c
    }()

    /// O macOS ignora Caps Lock simulado; e preciso ligar o estado direto no sistema.
    private func alternarCaps() {
        IOHIDGetModifierLockState(hid, Int32(kIOHIDCapsLockState), &caps)
        caps.toggle()
        IOHIDSetModifierLockState(hid, Int32(kIOHIDCapsLockState), caps)
    }

    // Tela bloqueada: o que foi digitado e comparado com a senha do login, e so o sim/nao vai para o registro.
    // A senha fica so na memoria, enquanto ha alguem conectado.
    var senhaDoLogin: [UInt16] = []
    private var desbloqueando = false
    private var digitado: [UInt16] = []
    var bloqueada: () -> Bool = { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    private func pronto(_ l: UInt16) {
        for apertou in [true, false] {
            let e = CGEvent(keyboardEventSource: fonte, virtualKey: 49, keyDown: apertou)
            e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [l])
            enviar(e)
        }
    }

    /// Como no RDP: quem conectou ja deu a senha, entao ela destrava o Mac.
    /// A primeira tentativa e rapida; se o campo ainda nao estava pronto, limpa e repete uma vez com calma.
    func desbloquear(_ fila: DispatchQueue, _ aindaVale: @escaping () -> Bool, _ fim: @escaping () -> Void = {}) {
        guard !senhaDoLogin.isEmpty, bloqueada(), aindaVale() else { fim(); return }
        desbloqueando = true
        let inicio = ProcessInfo.processInfo.systemUptime
        func acabar(_ vez: Int) {
            desbloqueando = false; digitado = []
            log("desbloqueio automatico: \(bloqueada() ? "falhou" : "ok") tentativas=\(vez) em \(Int((ProcessInfo.processInfo.systemUptime - inicio) * 1000))ms")
            fim()
        }
        func tentar(_ vez: Int) {
            // O Backspace faz o campo da senha aparecer; na segunda vez, tambem apaga o que sobrou da primeira.
            for _ in 0..<(vez == 1 ? 1 : senhaDoLogin.count + 1) { tecla(51, true); tecla(51, false) }
            func conferir(_ n: Int) {
                guard aindaVale() else { desbloqueando = false; fim(); return }
                if !bloqueada() { acabar(vez); return }
                if n < (vez == 1 ? 40 : 60) { fila.asyncAfter(deadline: .now() + 0.05) { conferir(n + 1) }; return }
                if vez == 1 { tentar(2) } else { acabar(vez) }
            }
            func seguir(_ i: Int) {
                guard aindaVale() else { desbloqueando = false; fim(); return }
                guard bloqueada(), i <= senhaDoLogin.count else { acabar(vez); return }
                if i < senhaDoLogin.count { pronto(senhaDoLogin[i]); fila.asyncAfter(deadline: .now() + (vez == 1 ? 0.01 : 0.02)) { seguir(i + 1) }; return }
                tecla(36, true); tecla(36, false)
                conferir(0)
            }
            fila.asyncAfter(deadline: .now() + (vez == 1 ? 0.25 : 0.6)) { seguir(0) }
        }
        tentar(1)
    }

    /// Na tela bloqueada vai so o caractere pronto, sem Shift: la o Shift simulado mexe no campo da senha.
    private func letraBloqueada(_ textos: [UInt16]) {
        IOHIDGetModifierLockState(hid, Int32(kIOHIDCapsLockState), &caps)
        for var l in textos {
            if caps, let u = Unicode.Scalar(l) {
                let c = String(u), troca = c == c.lowercased() ? c.uppercased() : c.lowercased()
                if troca.utf16.count == 1 { l = troca.utf16.first! }
            }
            digitado.append(l)
            pronto(l)
        }
    }

    /// A letra que saiu no Windows. Os layouts podem ser diferentes (US Internacional la, ABNT2 aqui), entao a posicao nao basta.
    func letra(_ fisica: UInt16, _ textos: [UInt16]) {
        if desbloqueando { return }
        if teclas.isDisjoint(with: [55, 54, 59, 62]), bloqueada() { letraBloqueada(textos); return }
        for (i, l) in textos.enumerated() {
            guard let toques = letras.toques(l, fisica) else {
                // O layout do Mac nao tem essa letra: vai o caractere pronto.
                for apertou in [true, false] {
                    let e = CGEvent(keyboardEventSource: fonte, virtualKey: fisica, keyDown: apertou)
                    e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [l])
                    enviar(e)
                }
                continue
            }
            for (j, t) in toques.enumerated() {
                let reais = teclas.intersection([56, 60, 58, 61])
                let certo = !reais.isDisjoint(with: [56, 60]) == t.shift && !reais.isDisjoint(with: [58, 61]) == t.option
                if !certo {
                    for m in reais { tecla(m, false) }
                    if t.shift { tecla(56, true) }
                    if t.option { tecla(58, true) }
                }
                tecla(t.codigo, true)
                if i == textos.count - 1 && j == toques.count - 1 {
                    if let antes = trocadas[fisica], antes != t.codigo { tecla(antes, false) }
                    trocadas[fisica] = t.codigo
                } else { tecla(t.codigo, false) }
                if !certo {
                    if t.shift { tecla(56, false) }
                    if t.option { tecla(58, false) }
                    for m in reais { tecla(m, true) }
                }
            }
        }
    }

    /// Tecla como veio do Windows; ao soltar, solta a que foi mesmo apertada.
    func teclaDoWindows(_ codigo: UInt16, _ apertou: Bool) {
        if apertou {
            if desbloqueando { return }
            if Self.modificadores[codigo] != nil && teclas.contains(codigo) { return } // o Windows repete o Shift segurado; teclado de Mac, nao
            if [56, 60, 58, 61, 36, 76, 51, 53].contains(codigo), bloqueada() {
                switch codigo {
                case 36, 76:
                    digitado = []
                case 51: _ = digitado.popLast()
                case 53: digitado = []
                default: return
                }
            }
            tecla(codigo, true)
            return
        }
        let real = trocadas.removeValue(forKey: codigo) ?? codigo
        if teclas.contains(real) { tecla(real, false) } // acento a espera da letra nao chegou a apertar nada
    }

    func tecla(_ codigo: UInt16, _ apertou: Bool) {
        if codigo == 57 { if apertou && !teclas.contains(57) { alternarCaps(); teclas.insert(57) } else if !apertou { teclas.remove(57) }; return }
        if apertou { teclas.insert(codigo) } else { teclas.remove(codigo) }
        let e = CGEvent(keyboardEventSource: fonte, virtualKey: codigo, keyDown: apertou)
        if Self.modificadores[codigo] != nil || codigo == 63 { e?.type = .flagsChanged }
        enviar(e)
    }

    /// Se a tecla Globo (fn) ficou presa no Mac, solta.
    func soltarGlobo() {
        guard CGEventSource.keyState(.hidSystemState, key: 63) else { return }
        tecla(63, false)
        log("tecla Globo estava presa: solta")
    }

    /// Ao desconectar, nada pode ficar preso.
    func soltarTudo() {
        IOHIDGetModifierLockState(hid, Int32(kIOHIDCapsLockState), &caps)
        trocadas = [:]; digitado = []; senhaDoLogin = []; desbloqueando = false
        for t in teclas { tecla(t, false) }
        for b in botoes { botao(b, false) }
    }
}
