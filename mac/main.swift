// Command Remote Desktop - parte do Mac: transmite a tela em HEVC e recebe mouse, teclado e texto copiado.
// Mensagens: [tipo: 1 byte][tamanho: 4 bytes, big-endian][conteudo]
import AppKit
import Carbon
import CoreMedia
import IOKit.hidsystem
import IOKit.pwr_mgt
import Network
import OpenDirectory
import ScreenCaptureKit
import VideoToolbox

#if TESTE // so para o teste automatico
let PORTA: UInt16 = 25251
#else
let PORTA: UInt16 = 25250
#endif
let BITRATE_MAX = 80_000_000
let BITRATE_MIN = 1_500_000
let DE_FORA = 0.012 // segundos de ida e volta: acima disso a rede nao e a de casa
#if TESTE
let ESPERA_QUEDA = 3.0
#else
let ESPERA_QUEDA = 60.0 // tempo para reconectar depois de uma queda, antes de bloquear e devolver a tela
#endif

enum Msg {
    // cliente -> Mac
    static let entrar: UInt8 = 1, mover: UInt8 = 2, botao: UInt8 = 3, roda: UInt8 = 4, tecla: UInt8 = 5
    static let texto: UInt8 = 6, pedirChave: UInt8 = 7, ping: UInt8 = 8, recebido: UInt8 = 9
    static let arqInicio: UInt8 = 10, arqDados: UInt8 = 11, arqFim: UInt8 = 12, arqAck: UInt8 = 13, arqPedir: UInt8 = 14, arqCancelar: UInt8 = 15
    static let qualidade: UInt8 = 16, letra: UInt8 = 17, sair: UInt8 = 18, pausar: UInt8 = 19, copiaEspera: UInt8 = 20
    // Mac -> cliente
    static let resposta: UInt8 = 129, tela: UInt8 = 130, quadro: UInt8 = 131, textoMac: UInt8 = 132, pong: UInt8 = 133, cursor: UInt8 = 134, som: UInt8 = 135, fundo: UInt8 = 146, colarMenu: UInt8 = 147, versao: UInt8 = 148
    static let arqOferta: UInt8 = 140, arqDadosMac: UInt8 = 141, arqFimMac: UInt8 = 142, arqAckMac: UInt8 = 143, arqPronto: UInt8 = 144, arqErro: UInt8 = 145
}

/// Numero da conversa entre os dois lados. Quem nao diz o seu e de antes de ele existir: vale 1.
/// Mensagem nova que o outro lado pode ignorar nao muda nada aqui; mudanca de formato aumenta `atual`; `minimo` so sobe quando a versao antiga nao da mais para atender.
enum Protocolo {
    static let atual = 2, minimo = 1
    static func de(_ login: [String: String]) -> Int { Int(login["protocolo"] ?? "") ?? 1 }
}

func log(_ t: String) { FileHandle.standardError.write(Data("\(Date()) \(t)\n".utf8)) }

/// Os enderecos IPv4 desta maquina, com o nome da interface.
private func enderecos() -> [(rede: String, ip: UInt32)] {
    var lista: UnsafeMutablePointer<ifaddrs>?, achados: [(String, UInt32)] = []
    guard getifaddrs(&lista) == 0 else { return [] }
    defer { freeifaddrs(lista) }
    var p = lista
    while let i = p {
        defer { p = i.pointee.ifa_next }
        guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), i.pointee.ifa_flags & UInt32(IFF_RUNNING) != 0 else { continue }
        achados.append((String(cString: i.pointee.ifa_name), a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }))
    }
    return achados
}
private func escrito(_ ip: UInt32) -> String { "\(ip >> 24).\((ip >> 16) & 255).\((ip >> 8) & 255).\(ip & 255)" }

/// IP desta maquina no Tailscale (faixa 100.64.0.0/10), ou nil se ele estiver desligado.
func ipTailscale() -> String? { enderecos().first { $0.rede.hasPrefix("utun") && $0.ip >> 22 == 0x64400000 >> 22 }.map { escrito($0.ip) } }
/// IP na rede de casa (Wi-Fi ou cabo).
func ipLocal() -> String? { enderecos().filter { $0.rede.hasPrefix("en") && deRedePropria($0.ip) && $0.ip >> 16 != 0xA9FE }.min { $0.rede < $1.rede }.map { escrito($0.ip) } }

/// Redes de casa, VPN (inclusive a faixa do Tailscale) e o proprio Mac. Quem vem direto da internet nao e atendido, mesmo com a porta aberta no roteador.
func deRedePropria(_ ip: UInt32) -> Bool {
    ip >> 24 == 10 || ip >> 20 == 0xAC1 || ip >> 16 == 0xC0A8 || ip >> 22 == 0x64400000 >> 22 || ip >> 16 == 0xA9FE || ip >> 24 == 127
}
func deRedePropria(_ e: NWEndpoint) -> Bool {
    guard case .hostPort(let h, _) = e else { return false }
    func v4(_ a: IPv4Address) -> Bool { deRedePropria(a.rawValue.reduce(0) { $0 << 8 | UInt32($1) }) }
    switch h {
    case .ipv4(let a): return v4(a)
    case .ipv6(let a): return a.asIPv4.map(v4) ?? (a.isLinkLocal || a.isLoopback || a.rawValue[a.rawValue.startIndex] & 0xFE == 0xFC)
    default: return false
    }
}

extension Data {
    func u16(_ i: Int) -> UInt16 { UInt16(self[startIndex + i]) << 8 | UInt16(self[startIndex + i + 1]) }
    func i16(_ i: Int) -> Int16 { Int16(bitPattern: u16(i)) }
    func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) << 16 | UInt32(u16(i + 2)) }
    mutating func põe(_ v: UInt32) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }
}

// MARK: - Mouse e teclado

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

// MARK: - Captura e compressao

final class Video: NSObject, SCStreamOutput, SCStreamDelegate {
    private let fila: DispatchQueue
    private var stream: SCStream?
    private var encoder: VTCompressionSession?
    private var ultimo: CVPixelBuffer?
    private var ultimoEm = 0.0
    /// Enquanto as telas do Mac se reorganizam, quem assiste continua vendo a ultima imagem boa.
    var segurando = false, telaCerta: CGDirectDisplayID?
    /// Enquanto a senha entra sozinha, a tela de bloqueio nao vai para o Windows.
    var escondendo = false { didSet { if oldValue && !escondendo { quadroChave() } } }
    private var reforcos = 0
    private var pedirChave = true
    private var timer: DispatchSourceTimer?
    private var geracao = 0
    private var capturados = 0, comprimidos = 0, bytes = 0, tempo = 0.0
    private(set) var bitrate = 20_000_000
    private var comprimindo = 0, relogio = CMTime(value: 0, timescale: 90000), ultimaEntrada = 0.0
    var podeEnviar: () -> Bool = { false }
    var aoDesistir: () -> Void = {}
    var aoComprimir: (Bool, Data) -> Void = { _, _ in }
    var aoMudarTela: (Int, Int) -> Void = { _, _ in }
    var aoFalhar: (String) -> Void = { _ in }
    var comSom = true
    var aoOuvir: (Data) -> Void = { _ in }

    init(fila: DispatchQueue) { self.fila = fila }

    /// Teto escolhido por quem conectou.
    private(set) var limite = BITRATE_MAX
    func mudarLimite(_ mbps: Int) {
        limite = min(max(mbps * 1_000_000, BITRATE_MIN), BITRATE_MAX)
        mudarBitrate(min(20_000_000, limite))
    }

    /// O que a pessoa via por ultimo; nada, se ainda era a tela de bloqueio.
    var paraFundo: CVPixelBuffer? { escondendo ? nil : ultimo }

    func quadroChave() { pedirChave = true; reforcos = 0; if let u = ultimo { comprimir(u) } }

    func iniciar() {
        parar()
        geracao += 1
        let g = geracao
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { conteudo, erro in
            self.fila.async {
                guard g == self.geracao else { return }
                guard let tela = conteudo?.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? conteudo?.displays.first else {
                    self.aoFalhar(Idioma.aviso("Sem acesso à tela:") + " " + (erro?.localizedDescription ?? Idioma.aviso("nenhum monitor encontrado")))
                    return
                }
                self.abrir(tela, g)
            }
        }
    }

    #if TESTE
    /// Imagem sintetica rolando a 60 quadros por segundo, para medir compressao e rede sem capturar a tela.
    func iniciarTeste(_ w: Int, _ h: Int) {
        guard criarEncoder(w, h) else { return }
        aoMudarTela(w, h)
        var ruido = [UInt8](repeating: 0, count: w * h * 2)
        for i in stride(from: 0, to: ruido.count, by: 6) { let v: UInt8 = Int.random(in: 0..<5) == 0 ? 40 : 220; for k in 0..<min(6, ruido.count - i) { ruido[i + k] = v } }
        // Altura 1442 = uso comum, com texto de verdade: 9 s quase parado, 3 s rolando, e a pagina troca inteira.
        let uso = h == 1442
        if uso { ruido.withUnsafeMutableBytes { r in
            let c = CGContext(data: r.baseAddress!, width: w, height: h * 2, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            NSColor.white.set(); NSRect(x: 0, y: 0, width: w, height: h * 2).fill()
            let ps = "conexão mesa remota tela Mac rede quadro nitidez velocidade janela arquivo texto servidor usuário senha compilar função valor retorno".split(separator: " ")
            for col in 0..<4 { for l in 0..<143 { let x = (0..<14).map { _ in String(ps.randomElement()!) }.joined(separator: " ")
                NSAttributedString(string: String(x.prefix(105)), attributes: [.font: NSFont.systemFont(ofSize: 14)]).draw(at: NSPoint(x: 20 + col * 860, y: 10 + l * 20)) } }
        } }
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey: w,
            kCVPixelBufferHeightKey: h, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &pool)
        var n = 0
        let t = DispatchSource.makeTimerSource(queue: fila)
        t.schedule(deadline: .now(), repeating: 1.0 / 60)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &pb)
            guard let pb else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0)!, sy = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), uv = CVPixelBufferGetBaseAddressOfPlane(pb, 1)!
            let fase = n % 720, parado = uso && fase < 540
            if parado, fase != 0, n % 6 != 0 { n += 1; return }
            let salto = uso ? ((n / 720 * 577 + (parado ? 0 : (fase - 540) * 8)) % h) * w : (n * 8 % h) * w
            ruido.withUnsafeBytes { r in for l in 0..<h { memcpy(y + l * sy, r.baseAddress! + salto + l * w, w) }
                // Altura 1088 = alem do texto rolando, um video de 640x360 que muda inteiro a cada quadro.
                if h == 1088 { let k = Int.random(in: 0..<(w * h)); for l in 0..<360 { memcpy(y + (l + 100) * sy + 200, r.baseAddress! + k + l * w, 640) } } }
            if parado { for l in 0..<30 { memset(y + (l + 700) * sy + 900, n / 6 % 2 == 0 ? 40 : 220, 14) } }
            memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(pb, 1) * h / 2)
            CVPixelBufferUnlockBaseAddress(pb, [])
            n += 1
            self.capturados += 1
            self.comprimir(pb)
        }
        t.resume()
        timer = t
    }
    #endif

    private func abrir(_ tela: SCDisplay, _ g: Int) {
        let modo = CGDisplayCopyDisplayMode(tela.displayID)
        let w = (modo?.pixelWidth ?? tela.width) & ~1, h = (modo?.pixelHeight ?? tela.height) & ~1
        guard criarEncoder(w, h) else { aoFalhar(Idioma.aviso("Não foi possível iniciar a compressão de vídeo")); return }
        let c = SCStreamConfiguration()
        c.width = w
        c.height = h
        c.minimumFrameInterval = CMTime(value: 1, timescale: 120) // folga: pedir exatos 60 faz a captura pular quadros
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        c.colorSpaceName = CGColorSpace.sRGB
        c.showsCursor = false // o cursor vai separado e e desenhado no Windows, sem atraso
        c.queueDepth = 6
        c.capturesAudio = comSom
        c.sampleRate = 48000
        c.channelCount = 2
        c.excludesCurrentProcessAudio = true
        let s = SCStream(filter: SCContentFilter(display: tela, excludingWindows: []), configuration: c, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: fila)
            if comSom { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: fila) }
        } catch { aoFalhar(error.localizedDescription); return }
        stream = s
        aoMudarTela(w, h)
        s.startCapture { erro in
            if let erro { self.fila.async { if g == self.geracao { self.aoFalhar(Idioma.aviso("Captura:") + " \(erro.localizedDescription)") } } }
        }
        // Tela parada: recomprime o ultimo quadro algumas vezes, para o texto ficar nitido.
        let t = DispatchSource.makeTimerSource(queue: fila)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1)
        t.setEventHandler { [weak self] in
            guard let self, let u = self.ultimo, self.reforcos < (self.bitrate < 15_000_000 ? 15 : 6) else { return }
            if ProcessInfo.processInfo.systemUptime - self.ultimoEm > 0.1, self.comprimir(u) { self.reforcos += 1 }
        }
        t.resume()
        timer = t
        log("captura iniciada \(w)x\(h)")
    }

    func parar() {
        geracao += 1
        timer?.cancel(); timer = nil
        stream?.stopCapture { _ in }
        stream = nil
        if let e = encoder { VTCompressionSessionInvalidate(e) }
        encoder = nil
        ultimo = nil
        pedirChave = true
    }

    private func criarEncoder(_ w: Int, _ h: Int) -> Bool {
        let spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
        var s: VTCompressionSession?
        let r = VTCompressionSessionCreate(allocator: nil, width: Int32(w), height: Int32(h), codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: spec, imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &s)
        guard r == noErr, let s else { log("encoder: erro \(r)"); return false }
        func set(_ k: CFString, _ v: Any) {
            let r = VTSessionSetProperty(s, key: k, value: v as CFTypeRef)
            if r != noErr { log("encoder: \(k) nao aceito (\(r))") }
        }
        set(kVTCompressionPropertyKey_RealTime, true)
        set(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, w * h > 6_000_000) // em 4K, a qualidade maxima nao acompanha 60 quadros
        set(kVTCompressionPropertyKey_AllowFrameReordering, false)
        set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_HEVC_Main_AutoLevel)
        set(kVTCompressionPropertyKey_ExpectedFrameRate, 60)
        set(kVTCompressionPropertyKey_MaxKeyFrameInterval, 36000)
        set(kVTCompressionPropertyKey_AverageBitRate, bitrate)
        set(kVTCompressionPropertyKey_ColorPrimaries, kCMFormatDescriptionColorPrimaries_ITU_R_709_2)
        set(kVTCompressionPropertyKey_TransferFunction, kCMFormatDescriptionTransferFunction_ITU_R_709_2)
        set(kVTCompressionPropertyKey_YCbCrMatrix, kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
        VTCompressionSessionPrepareToEncodeFrames(s)
        encoder = s
        comprimindo = 0
        return true
    }

    /// Resumo desde a ultima chamada, para o registro.
    func resumo() -> String? {
        defer { capturados = 0; comprimidos = 0; bytes = 0; tempo = 0 }
        guard comprimidos > 30 else { return nil }
        return "capturados=\(capturados) comprimidos=\(comprimidos) ms=\(String(format: "%.1f", tempo / Double(comprimidos) * 1000)) kB=\(bytes / 1000) alvo=\(bitrate / 1_000_000)M"
    }

    func mudarBitrate(_ novo: Int) {
        let n = min(max(novo, BITRATE_MIN), limite)
        guard n != bitrate else { return }
        bitrate = n
        if let e = encoder { VTSessionSetProperty(e, key: kVTCompressionPropertyKey_AverageBitRate, value: n as CFNumber) }
    }

    func stream(_ s: SCStream, didOutputSampleBuffer amostra: CMSampleBuffer, of tipo: SCStreamOutputType) {
        if s === stream, tipo == .audio { ouvir(amostra); return }
        guard s === stream, tipo == .screen, let img = CMSampleBufferGetImageBuffer(amostra),
              let info = (CMSampleBufferGetSampleAttachmentsArray(amostra, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let bruto = info[.status] as? Int, SCFrameStatus(rawValue: bruto) == .complete else { return }
        if segurando { return }
        if let telaCerta, CGMainDisplayID() != telaCerta { return }
        ultimo = img
        ultimoEm = ProcessInfo.processInfo.systemUptime
        reforcos = 0
        capturados += 1
        comprimir(img)
    }

    /// Som em PCM 16 bits; silencio nao e enviado. Na economia de dados, vai em 24 kHz mono.
    private func ouvir(_ a: CMSampleBuffer) {
        let n = CMSampleBufferGetNumSamples(a)
        guard n > 0 else { return }
        try? a.withAudioBufferList { lista, _ in
            guard lista.count > 0, let p0 = lista[0].mData?.assumingMemoryBound(to: Float32.self) else { return }
            let intercalado = lista.count == 1 && lista[0].mNumberChannels == 2
            let p1 = lista.count > 1 ? lista[1].mData?.assumingMemoryBound(to: Float32.self) : nil
            func e(_ i: Int) -> Float { intercalado ? p0[i * 2] : p0[i] }
            func d(_ i: Int) -> Float { intercalado ? p0[i * 2 + 1] : (p1 ?? p0)[i] }
            func i16(_ v: Float) -> Int16 { Int16(max(-1, min(1, v)) * 32767) }
            var pcm: [Int16] = []
            let leve = limite <= 6_000_000
            if leve { for i in stride(from: 0, to: n - 1, by: 2) { pcm.append(i16((e(i) + d(i) + e(i + 1) + d(i + 1)) / 4)) } }
            else { pcm.reserveCapacity(n * 2); for i in 0..<n { pcm.append(i16(e(i))); pcm.append(i16(d(i))) } }
            guard pcm.contains(where: { $0 != 0 }) else { return }
            var m = Data(); m.põe(leve ? 24000 : 48000); m.append(leve ? 1 : 2)
            pcm.withUnsafeBytes { m.append(contentsOf: $0) }
            aoOuvir(m)
        }
    }

    func stream(_ s: SCStream, didStopWithError erro: Error) {
        fila.async {
            guard s === self.stream else { return }
            log("captura parou: \(erro.localizedDescription)")
            self.parar()
            let g = self.geracao
            self.fila.asyncAfter(deadline: .now() + 1) { if g == self.geracao { self.iniciar() } }
        }
    }

    /// O quadro e descartado ANTES de comprimir quando a rede esta atrasada: assim a sequencia nunca quebra.
    @discardableResult
    private func comprimir(_ img: CVPixelBuffer) -> Bool {
        // No maximo dois quadros dentro do compressor: fila ali e so atraso.
        guard !escondendo, let e = encoder, comprimindo < 2, podeEnviar() else { return false }
        let opcoes = pedirChave ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        pedirChave = false
        let g = geracao, inicio = ProcessInfo.processInfo.systemUptime
        // O compressor da mais bytes a um quadro que vem depois de uma pausa. Limitar a pausa evita um quadro enorme numa rede fraca.
        relogio = relogio + CMTime(seconds: min(max(inicio - ultimaEntrada, 1.0 / 120), 1.0 / 40), preferredTimescale: 90000)
        ultimaEntrada = inicio
        comprimindo += 1
        let r = VTCompressionSessionEncodeFrame(e, imageBuffer: img, presentationTimeStamp: relogio,
            duration: .invalid, frameProperties: opcoes, infoFlagsOut: nil) { status, _, saida in
            guard status == noErr, let saida, let (chave, dados) = Self.annexB(saida) else {
                self.fila.async { guard g == self.geracao else { return }; self.comprimindo -= 1; self.pedirChave = true; self.aoDesistir() }
                return
            }
            let durou = ProcessInfo.processInfo.systemUptime - inicio
            self.fila.async {
                guard g == self.geracao else { return }
                self.comprimindo -= 1; self.comprimidos += 1; self.bytes += dados.count; self.tempo += durou
                self.aoComprimir(chave, dados)
            }
        }
        if r != noErr { pedirChave = true; comprimindo -= 1; aoDesistir() }
        return r == noErr
    }

    private static func annexB(_ a: CMSampleBuffer) -> (Bool, Data)? {
        guard let bloco = CMSampleBufferGetDataBuffer(a) else { return nil }
        let anexos = CMSampleBufferGetSampleAttachmentsArray(a, createIfNecessary: false) as? [[CFString: Any]]
        let chave = !((anexos?.first?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false)
        let inicio: [UInt8] = [0, 0, 0, 1]
        var out = Data()
        if chave, let f = CMSampleBufferGetFormatDescription(a) {
            var n = 0
            CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: 0, parameterSetPointerOut: nil,
                parameterSetSizeOut: nil, parameterSetCountOut: &n, nalUnitHeaderLengthOut: nil)
            for i in 0..<n {
                var p: UnsafePointer<UInt8>?
                var tam = 0
                CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p,
                    parameterSetSizeOut: &tam, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                if let p { out.append(contentsOf: inicio); out.append(p, count: tam) }
            }
        }
        let total = CMBlockBufferGetDataLength(bloco)
        var b = [UInt8](repeating: 0, count: total)
        guard CMBlockBufferCopyDataBytes(bloco, atOffset: 0, dataLength: total, destination: &b) == noErr else { return nil }
        var i = 0
        while i + 4 <= total {
            let n = Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard n > 0, i + 4 + n <= total else { return nil }
            out.append(contentsOf: inicio)
            out.append(contentsOf: b[(i + 4)..<(i + 4 + n)])
            i += 4 + n
        }
        return (chave, out)
    }
}

// MARK: - Servidor

final class Servidor {
    private let fila = DispatchQueue(label: "command-remote", qos: .userInteractive)
    private lazy var video = Video(fila: fila)
    private let entrada = Entrada()
    // Copia grande que ficou no Windows: so vem quando colarem. O "Colar" de um menu fica segurado ate ela chegar.
    private var espera = -1 // changeCount do lugar guardado na area de transferencia
    private var colarPreso: CGPoint?
    private var menuDoBotaoDireito: CGPoint? // onde abriram o menu; vazio = menu la de cima
    private var menuPreso: CGPoint?
    private var embaixo: AXUIElement?

    private func marcarEspera() {
        colarPreso = nil
        let pasta = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.command-remote-desktop/espera", isDirectory: true)
        // Se um programa colar por outro caminho, sai este recado, e nao a copia antiga do Mac.
        let u = pasta.appendingPathComponent(Idioma.aviso("A cópia ainda está no Windows") + ".txt")
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try? Idioma.aviso("Para trazer os arquivos, cole de novo com Ctrl+V.").write(to: u, atomically: true, encoding: .utf8)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([u as NSURL])
        mudancaTexto = NSPasteboard.general.changeCount
        espera = mudancaTexto
    }

    private func clicar(_ b: UInt8, _ apertou: Bool) {
        if apertou {
            if b == 0, espera == NSPasteboard.general.changeCount, MenuColar.sob(entrada.ponteiro) {
                // Fecha o menu ja, como num clique normal. Quando a copia chegar, ele e aberto e clicado de novo no mesmo lugar.
                colarPreso = entrada.ponteiro; menuPreso = menuDoBotaoDireito
                entrada.toque(53) // Esc
                let onde = menuPreso, c = cliente
                fila.asyncAfter(deadline: .now() + 0.35) { [self] in // o menu some aos poucos
                    guard c === cliente, colarPreso != nil else { return }
                    embaixo = onde.flatMap { MenuColar.elemento($0) }
                    enviar(Msg.colarMenu, Data())
                }
                return
            }
            // Botao direito, ou Control + clique, abre o menu ali. Qualquer outro clique e o menu Editar, la em cima.
            if b == 1 { menuDoBotaoDireito = entrada.ponteiro } else if b == 0 { menuDoBotaoDireito = nil }
        }
        entrada.botao(b, apertou) // soltar um botao que nao foi apertado nao faz nada
    }

    /// A copia chegou: cola onde a pessoa tinha pedido.
    private func soltarColar(_ vez: Int = 0) {
        guard let p = colarPreso, let c = cliente else { return }
        func depois(_ s: Double, _ f: @escaping () -> Void) { fila.asyncAfter(deadline: .now() + s) { [self] in if c === cliente, colarPreso == p { f() } } }
        // Esta arrastando alguma coisa: espera soltar.
        if entrada.apertando { if vez < 50 { depois(0.1) { [self] in soltarColar(vez + 1) } } else { desistirDoMenu("mouse apertado") }; return }
        guard let r = menuPreso else { colarPreso = nil; entrada.colar(); log("colou pelo teclado"); return } // menu Editar: e o mesmo que Command+V
        // Mudaram de janela enquanto a copia vinha: nao cola no lugar errado.
        guard let antes = embaixo, let agora = MenuColar.elemento(r), CFEqual(antes, agora) else { desistirDoMenu("o lugar mudou"); return }
        let volta = entrada.ponteiro
        entrada.voltar(a: r); entrada.botao(1, true); entrada.botao(1, false)
        func achar(_ n: Int) {
            depois(0.08) { [self] in
                if n == 1 { entrada.voltar(a: p) }
                guard n > 1, MenuColar.sob(p) else {
                    if n < 12 { achar(n + 1) } else { entrada.toque(53); entrada.voltar(a: volta); desistirDoMenu("o menu nao abriu igual") }
                    return
                }
                entrada.botao(0, true); entrada.botao(0, false)
                colarPreso = nil
                entrada.voltar(a: volta)
                log("colou pelo menu")
            }
        }
        achar(0)
    }

    private func desistirDoMenu(_ motivo: String) {
        colarPreso = nil
        log("nao colou pelo menu: \(motivo)")
        enviar(Msg.arqErro, Data(Idioma.aviso("A cópia chegou ao Mac. Agora é só colar de novo.").utf8))
    }
    private lazy var arquivos = Transferencias { [unowned self] t, d in fila.async { self.enviar(t, d) } }
    private var escuta: NWListener?
    private var ipAtual: String?, identidade: sec_identity_t?
    private var cliente: NWConnection?
    private var emVoo = 0
    // Hora de saida de cada quadro sem confirmacao, e quanto demoraram os ultimos: e assim que se ve a rede encher.
    private var saidas: [(quando: Double, bytes: Int, livre: Bool)] = [], capacidade = 0.0, entregues = 0, sondando = true, sozinho = false, baseVista = 0.0, pico = 0
    private var atrasos: [Double] = [], menorAtraso = 1.0, mandados = 0, ultimaQueda = 0.0, quedas = 0, antesDaQueda = 0
    private var telaVirtual: TelaVirtual?, saidaTela = 0
    private var fundo: Data?
    private var telaPronta = false, mudouEm = 0.0, avisoTela = 0, retomadas = 0, retomando = false, monitores: [CGDirectDisplayID] = []
    private var querCopiar = true, querBloquear = false, querApagar = false, apagado = false, saiuDeProposito = false
    private var pulados = 0, puladosTotal = 0, puladosMedindo = 0, puladosSemSaida = 0
    private var pausado = false // a janela no Windows esta minimizada: som e conexao seguem, imagem nao
    // Imagem espera aqui, e nao dentro da conexao: assim som, cursor e respostas passam na frente dela.
    private var imagens: [Data] = [], saindo = false
    private var menorRecente = 1.0 // menor atraso desde a ultima vez que o normal da rede foi confirmado
    private var ultimoCursor = Data()
    private var falhas: [String: [Date]] = [:], jaEntraram: Set<String> = []
    private var timers: [DispatchSourceTimer] = []
    private var mudancaTexto = 0
    private var energia: IOPMAssertionID = 0
    private var atividade: NSObjectProtocol?
    private var travando = false // o app caiu no meio de uma sessao: bloqueia o Mac antes de atender alguem
    private var permitindo = true // a chave do menu
    var aoMudar: (Estado) -> Void = { _ in }

    private func aCada(_ s: Double, _ f: @escaping () -> Void) {
        let t = DispatchSource.makeTimerSource(queue: fila)
        t.schedule(deadline: .now() + s, repeating: s)
        t.setEventHandler(handler: f)
        t.resume()
        timers.append(t)
    }

    /// Le o layout do teclado do Mac (na thread principal) e entrega para a fila que trata as teclas.
    func lerLayout() {
        let l = Letras(tipoTeclado: entrada.tipoTeclado)
        fila.async { self.entrada.letras = l }
    }

    func iniciar() {
        // A porta primeiro: nada do que vem depois pode atrasar ou impedir o acesso.
        fila.async { [self] in
            video.podeEnviar = { [unowned self] in
                guard cliente != nil, !pausado else { return false }
                let agora = ProcessInfo.processInfo.systemUptime
                var espera = saidas.first.map { agora - $0.quando } ?? 0
                if espera > 8 { emVoo = 0; saidas = []; espera = 0 }
                // Se o quadro mais antigo ja espera demais, a rede esta cheia: mandar outro so aumentaria o atraso.
                if sondando ? emVoo > 0 : emVoo >= 30 || espera > menorAtraso + 0.08 {
                    pulados += 1; puladosTotal += 1
                    if sondando { puladosMedindo += 1 } else if !imagens.isEmpty { puladosSemSaida += 1 }
                    return false
                }
                sozinho = sondando
                emVoo += 1
                return true
            }
            video.aoComprimir = { [unowned self] chave, dados in
                saidas.append((ProcessInfo.processInfo.systemUptime, dados.count, saidas.isEmpty))
                mandados += dados.count
                enviarImagem(Msg.quadro, Data([chave ? 1 : 0]) + dados)
            }
            video.aoDesistir = { [unowned self] in emVoo = max(0, emVoo - 1) }
            video.aoOuvir = { [unowned self] d in enviar(Msg.som, d) }
            arquivos.aoColocar = { [unowned self] urls, id in
                fila.async { [self] in // na mesma fila de quem vigia as copias, para nao oferecer de volta ao Windows
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects(urls)
                    mudancaTexto = NSPasteboard.general.changeCount
                    enviar(Msg.arqPronto, id)
                    soltarColar()
                }
            }
            arquivos.aoColocarImagem = { [unowned self] png, id in
                let tiff = Imagens.tiff(png)
                fila.async { [self] in
                    Imagens.colocar(png, tiff, em: .general)
                    mudancaTexto = NSPasteboard.general.changeCount
                    log("imagem recebida: \(png.count / 1024) kB")
                    enviar(Msg.arqPronto, id)
                    soltarColar()
                }
            }
            video.aoMudarTela = { [unowned self] w, h in
                emVoo = 0
                saidas = []
                var d = Data(); d.põe(UInt32(w)); d.põe(UInt32(h))
                enviarImagem(Msg.tela, d) // na mesma fila: nunca passa na frente de um quadro da tela anterior
            }
            video.aoFalhar = { [unowned self] motivo in
                log(motivo)
                if let c = cliente { recusar(c, motivo) }
            }
            if Pendencia.existe {
                travando = true
                Privacidade.bloquear(fila) { [self] ok in
                    log("o app fechou no meio de uma sessao: mac bloqueado: \(ok ? "sim" : "nao")")
                    if ok { Pendencia.limpar() }
                    travando = false
                    abrirPorta()
                }
            }
            abrirPorta()
            aCada(5) { [unowned self] in abrirPorta() }
            aCada(0.25) { [unowned self] in ajustarQualidade() }
            aCada(5) { [unowned self] in if cliente != nil, let r = video.resumo() { log("5s: \(r) pulados=\(puladosTotal) medindo=\(puladosMedindo) semsaida=\(puladosSemSaida) rede=\(Int(menorAtraso * 1000))ms cabe=\(Int(capacidade / 1_000_000))M"); puladosTotal = 0; puladosMedindo = 0; puladosSemSaida = 0 } }
            aCada(1.0 / 30) { [unowned self] in verCursor() }
            aCada(0.4) { [unowned self] in verTextoCopiado() }
            aCada(1) { [unowned self] in manterApagado(); conferirMesa() }
        }
        CGDisplayRegisterReconfigurationCallback({ _, _, eu in
            Unmanaged<Servidor>.fromOpaque(eu!).takeUnretainedValue().telasMudaram()
        }, Unmanaged.passUnretained(self).toOpaque())
        lerLayout()
        DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in self?.lerLayout() }
        Fundo.papelDeParede { [self] d in fila.async { if self.fundo == nil { self.fundo = d } } }
    }

    /// Atende em todas as redes deste Mac, sempre com TLS e com a identidade dele. Quem pode falar com ele, `receber` decide.
    private func abrirPorta() {
        if travando { return }
        if identidade == nil { aoMudar(.chaves); identidade = Identidade.abrir() } // o macOS pode perguntar na tela e parar aqui ate alguem responder
        guard let identidade else { return }
        guard permitindo else { aoMudar(.desligado); return }
        let ip = ipTailscale() ?? ipLocal()
        if escuta != nil {
            if ip != ipAtual { ipAtual = ip; if cliente == nil { mostrarPronto() } }
            return
        }
        ipAtual = ip
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 3
        tcp.keepaliveCount = 3
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identidade)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_tls_resumption_enabled(tls.securityProtocolOptions, false)
        let p = NWParameters(tls: tls, tcp: tcp)
        p.allowLocalEndpointReuse = true
        #if TESTE // aceita qualquer senha: nunca pode ser visto de fora
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: PORTA)!)
        let novo = try? NWListener(using: p)
        #else
        let novo = try? NWListener(using: p, on: NWEndpoint.Port(rawValue: PORTA)!)
        #endif
        guard let l = novo else { return }
        l.stateUpdateHandler = { [weak self, weak l] estado in
            guard let self, let l, l === self.escuta else { return }
            switch estado {
            case .ready: log("escutando em \(PORTA)"); self.mostrarPronto()
            case .failed(let e): log("porta: \(e)"); l.cancel(); self.escuta = nil
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.receber(c) }
        escuta = l
        l.start(queue: fila)
    }
    private func mostrarPronto() { aoMudar(!permitindo ? .desligado : ipAtual == nil ? .semRede : .pronto) }

    /// Desligado, a porta fecha e quem estava conectado sai sabendo por que. O Mac bloqueia na hora, se a sessao pediu.
    func permitir(_ sim: Bool) {
        fila.async { [self] in
            guard sim != permitindo else { return }
            permitindo = sim
            log("acesso remoto \(sim ? "ligado" : "desligado")")
            if sim { abrirPorta(); return }
            escuta?.cancel(); escuta = nil
            if let c = cliente { saiuDeProposito = true; encerrar(c); recusar(c, Idioma.aviso("O acesso remoto foi desligado neste Mac.")) }
            mostrarPronto()
        }
    }

    private func receber(_ c: NWConnection) {
        guard deRedePropria(c.endpoint) else { log("recusado, veio da internet"); c.cancel(); return }
        c.stateUpdateHandler = { [weak self, weak c] estado in
            guard let self, let c else { return }
            switch estado {
            case .failed, .cancelled: self.encerrar(c)
            default: break
            }
        }
        c.start(queue: fila)
        fila.asyncAfter(deadline: .now() + 15) { [weak self, weak c] in
            if let self, let c, c !== self.cliente { c.cancel() }
        }
        ler(c)
    }

    private func ler(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 5, maximumLength: 5) { [weak self] cab, _, _, erro in
            guard let self, let cab, cab.count == 5, erro == nil else { c.cancel(); return }
            let tipo = cab[cab.startIndex], n = Int(cab.u32(1))
            // Antes do login, so aceita mensagem pequena.
            guard n <= (c === self.cliente ? 8_000_000 : 4096) else { c.cancel(); return }
            if n == 0 { self.tratar(c, tipo, Data()); self.ler(c); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, erro in
                guard let d, d.count == n, erro == nil else { c.cancel(); return }
                self.tratar(c, tipo, d)
                self.ler(c)
            }
        }
    }

    private func tratar(_ c: NWConnection, _ tipo: UInt8, _ d: Data) {
        if tipo == Msg.entrar { if c !== cliente { login(c, d) }; return }
        guard c === cliente else { c.cancel(); return }
        switch tipo {
        case Msg.mover where d.count == 4: entrada.mover(d.u16(0), d.u16(2))
        case Msg.botao where d.count == 6:
            entrada.mover(d.u16(2), d.u16(4))
            clicar(d[d.startIndex], d[d.startIndex + 1] == 1)
        case Msg.roda where d.count == 4: entrada.roda(d.i16(0), d.i16(2))
        case Msg.tecla where d.count == 3: entrada.teclaDoWindows(d.u16(0), d[d.startIndex + 2] == 1)
        case Msg.letra where d.count >= 4 && d.count <= 12 && d.count % 2 == 0:
            entrada.letra(d.u16(0), stride(from: 2, to: d.count, by: 2).map { d.u16($0) })
        case Msg.texto:
            if let t = String(data: d, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t, forType: .string)
                mudancaTexto = NSPasteboard.general.changeCount
            }
        case Msg.pedirChave: video.quadroChave()
        case Msg.pausar where d.count == 1:
            pausado = d[d.startIndex] == 1
            log(pausado ? "imagem pausada" : "imagem de volta")
            if !pausado { atrasos = []; baseVista = ProcessInfo.processInfo.systemUptime; video.quadroChave() }
        case Msg.sair: saiuDeProposito = true; c.cancel(); encerrar(c)
        case Msg.ping: enviar(Msg.pong, d)
        case Msg.arqInicio...Msg.arqCancelar:
            if tipo == Msg.arqCancelar { colarPreso = nil }
            arquivos.tratar(tipo, d)
        case Msg.copiaEspera: marcarEspera()
        case Msg.recebido:
            emVoo = max(0, emVoo - 1)
            if !saidas.isEmpty {
                let agora = ProcessInfo.processInfo.systemUptime, q = saidas.removeFirst(), a = agora - q.quando
                atrasos.append(a)
                menorRecente = min(menorRecente, a)
                entregues += q.bytes
                // Quadro grande que viajou sem fila na frente: o tempo a mais que ele levou diz quanto a rede entrega.
                if !sondando, q.livre, q.bytes > 60_000, a - menorAtraso > max(0.006, a / 8) { // diferenca pequena demais nao mede nada
                    let v = Double(q.bytes) * 8 / (a - menorAtraso)
                    capacidade = capacidade == 0 ? v : capacidade + (v - capacidade) * (v > capacidade ? 0.5 : 0.3)
                }
                // Quadro que viajou sozinho mostra o atraso real da rede, sem fila.
                if sondando && sozinho { sondando = false; menorAtraso = a; baseVista = agora; menorRecente = 1 }
                else if a < menorAtraso * 1.1 { menorAtraso = min(a, menorAtraso); baseVista = agora; menorRecente = 1 }
            }
        case Msg.qualidade where d.count == 2: video.mudarLimite(Int(d.u16(0))); log("qualidade \(d.u16(0))M")
        default: break
        }
    }

    private func login(_ c: NWConnection, _ d: Data) {
        // Por origem: quem erra a senha em outro computador nao tranca o dono do lado de fora.
        var origem = "?"
        if case .hostPort(let h, _) = c.endpoint { origem = "\(h)" }
        for (k, v) in falhas { let r = v.filter { $0.timeIntervalSinceNow > -300 }; falhas[k] = r.isEmpty ? nil : r }
        let j = try? JSONSerialization.jsonObject(with: d) as? [String: String]
        Idioma.cliente = Idioma.escolher(j?["idioma"] ?? "en")
        guard falhas[origem, default: []].count < 5, jaEntraram.contains(origem) || falhas.values.reduce(0, { $0 + $1.count }) < 40 else { recusar(c, Idioma.aviso("Muitas tentativas. Espere 5 minutos.")); return }
        guard let j, let usuario = j["usuario"], let senha = j["senha"] else { c.cancel(); return }
        let protocolo = Protocolo.de(j)
        guard protocolo >= Protocolo.minimo else { recusar(c, Idioma.aviso("O app deste computador é antigo demais para este Mac. Atualize-o.")); return }
        log("windows: versao \((j["versao"] ?? "antiga").prefix(20)) protocolo \(protocolo)")
        falhas[origem, default: []].append(Date()) // conta ja como falha, para tentativas simultaneas nao furarem o limite
        DispatchQueue.global().async {
            #if TESTE
            var ok = true
            #else
            var ok = false
            #endif
            if usuario == NSUserName(), !senha.isEmpty,
               let no = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication)),
               let reg = try? no.record(withRecordType: kODRecordTypeUsers, name: usuario, attributes: nil) {
                ok = (try? reg.verifyPassword(senha)) != nil
            }
            self.fila.async {
                guard ok else { log("login recusado de \(c.endpoint)"); self.recusar(c, Idioma.aviso("Usuário ou senha incorretos.")); return }
                self.falhas[origem] = nil; self.jaEntraram.insert(origem)
                self.video.comSom = j["som"] != "0"
                self.aceitar(c, Int(j["maxMbps"] ?? "") ?? 80, j["tela"] ?? "", bloquear: j["bloquear"] == "1")
                if c === self.cliente {
                    self.querCopiar = j["copiar"] != "0"
                    self.querApagar = j["apagar"] == "1"
                    if self.apagado && !self.querApagar { self.devolverMonitor() }
                    self.manterApagado()
                }
                guard c === self.cliente else { return }
                self.entrada.soltarGlobo()
                self.entrada.senhaDoLogin = Array(senha.utf16)
                #if !TESTE // o teste nunca digita na tela de senha de verdade
                if self.entrada.bloqueada() { self.video.escondendo = true; self.entrarSozinho(c, 0) }
                #endif
            }
        }
    }

    /// Espera a tela virtual assumir (a troca de tela limparia o campo no meio) e o monitor acordar; dai digita e mostra o Mac ja aberto.
    private func entrarSozinho(_ c: NWConnection, _ vez: Int) {
        guard c === cliente else { return }
        let pronta = telaPronta && !retomando && !video.segurando && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        if !pronta && vez < 40 { fila.asyncAfter(deadline: .now() + 0.1) { self.entrarSozinho(c, vez + 1) }; return }
        fila.asyncAfter(deadline: .now() + 0.25) {
            self.entrada.desbloquear(self.fila, { c === self.cliente }) {
                // Um instante para a animacao de entrada acabar. Se falhou, mostra a tela de senha para a pessoa digitar.
                self.fila.asyncAfter(deadline: .now() + 0.35) { if c === self.cliente { self.video.escondendo = false } }
            }
        }
    }

    private func recusar(_ c: NWConnection, _ motivo: String) {
        c.send(content: pacote(Msg.resposta, Data([0]) + Data(motivo.utf8)), completion: .contentProcessed { _ in c.cancel() })
    }

    private func aceitar(_ c: NWConnection, _ maxMbps: Int, _ tela: String, bloquear: Bool) {
        guard c.state == .ready else { return }
        guard permitindo else { recusar(c, Idioma.aviso("O acesso remoto foi desligado neste Mac.")); return }
        #if !TESTE
        guard CGPreflightScreenCaptureAccess() else { recusar(c, Idioma.aviso("Libere a Gravação de Tela para o Command Remote Desktop, nos Ajustes do Mac.")); return }
        #endif
        if let antigo = cliente { encerrar(antigo); recusar(antigo, Idioma.aviso("Outro computador se conectou a este Mac.")) }
        cliente = c
        // Antes de tudo: se o app cair ja no comeco, quem abrir depois sabe que tem de bloquear.
        querBloquear = bloquear
        if bloquear { Pendencia.marcar() } else { Pendencia.limpar() }
        video.escondendo = false; video.segurando = false; video.telaCerta = nil
        saiuDeProposito = false
        colarPreso = nil
        ultimoCursor = Data()
        emVoo = 0
        pulados = 0
        mudancaTexto = NSPasteboard.general.changeCount
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Command Remote Desktop conectado" as CFString, &energia)
        var id: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Command Remote Desktop" as CFString, kIOPMUserActiveLocal, &id)
        enviar(Msg.resposta, Data([1]) + Data((AXIsProcessTrusted() ? "" : Idioma.aviso("Libere a Acessibilidade para usar mouse e teclado.")).utf8))
        enviar(Msg.versao, (try? JSONEncoder().encode(["protocolo": "\(Protocolo.atual)", "versao": VERSAO_DO_APP])) ?? Data()) // um Windows antigo ignora
        if let fundo { enviar(Msg.fundo, fundo) }
        // Sem isto o macOS desacelera o app, por ele ficar em segundo plano (App Nap).
        atividade = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Command Remote Desktop conectado")
        log("conectado: \(c.endpoint)")
        aoMudar(.conectado)
        video.mudarLimite(maxMbps)
        pausado = false; imagens = []; saindo = false; menorRecente = 1; puladosMedindo = 0; puladosSemSaida = 0
        atrasos = []; saidas = []; menorAtraso = 1; mandados = 0; entregues = 0; sondando = true; sozinho = false; quedas = 0; antesDaQueda = 0; pico = 0; capacidade = 0
        prepararTela(tela)
    }

    /// `pedido` = "3440x1440" para uma tela virtual desse tamanho, ou vazio para a tela do proprio Mac.
    private func prepararTela(_ pedido: String) {
        saidaTela += 1
        telaPronta = false
        #if TESTE
        telaPronta = true
        let p = pedido.split(separator: "x").compactMap { Int($0) }
        video.iniciarTeste(p.count == 2 ? p[0] : 1920, p.count == 2 ? p[1] : 1080)
        #else
        let dobro = pedido.hasSuffix("@2")
        let p = pedido.replacingOccurrences(of: "@2", with: "").split(separator: "x").compactMap { UInt32($0) }
        let quer = p.count == 2 && (800...5120).contains(p[0]) && (600...2880).contains(p[1]) ? (p[0] & ~1, p[1] & ~1) : nil
        if quer == nil && telaVirtual == nil || telaVirtual != nil && quer != nil && telaVirtual!.largura == quer!.0 && telaVirtual!.altura == quer!.1 && telaVirtual!.dobro == dobro {
            telaPronta = true
            video.iniciar()
            return
        }
        telaVirtual = nil
        let s = saidaTela
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let t = quer.flatMap { TelaVirtual.criar(largura: $0.0, altura: $0.1, dobro: dobro) }
            func seguir(_ vez: Int) {
                if let t, !t.pronta, vez < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { seguir(vez + 1) }; return }
                let ok = t.map { $0.pronta && $0.assumirMesa() } ?? false
                if quer != nil { log("tela virtual \(pedido): criada=\(t != nil) assumiu=\(ok) recusas=\(t?.variante ?? 4) espera=\(vez * 100)ms") }
                self.fila.asyncAfter(deadline: .now() + 0.8) {
                    guard s == self.saidaTela, self.cliente != nil else { return }
                    self.telaVirtual = ok ? t : nil
                    self.telaPronta = true
                    self.video.iniciar()
                }
            }
            seguir(0)
        }
        #endif
    }

    /// O Mac vai reiniciar ou desligar: avisa quem esta conectado, para a janela fechar em vez de tentar de novo.
    func despedir() {
        let foi = DispatchSemaphore(value: 0)
        fila.async { [self] in
            guard let c = cliente else { foi.signal(); return }
            log("despedida: o Mac vai desligar ou reiniciar")
            c.send(content: pacote(Msg.resposta, Data([0])), completion: .contentProcessed { _ in foi.signal() })
        }
        if foi.wait(timeout: .now() + 1.5) == .success { usleep(300_000) } // da tempo de sair pela rede
    }

    /// O app vai fechar com alguem conectado, ou logo depois de uma queda: bloqueia antes, porque sem ele ninguem mais bloqueia.
    func bloquearAoSair() {
        let foi = DispatchSemaphore(value: 0)
        fila.async { [self] in
            guard Pendencia.existe else { foi.signal(); return }
            Privacidade.bloquear(fila) { ok in
                log("mac bloqueado ao fechar o app: \(ok ? "sim" : "nao")")
                if ok { Pendencia.limpar() }
                foi.signal()
            }
        }
        _ = foi.wait(timeout: .now() + 4)
    }

    private func encerrar(_ c: NWConnection) {
        guard c === cliente else { return }
        cliente = nil
        if let u = video.paraFundo { DispatchQueue.global(qos: .utility).async { if let d = Fundo.desfocar(CIImage(cvPixelBuffer: u)) { self.fila.async { self.fundo = d } } } }
        video.parar()
        arquivos.parar()
        entrada.soltarTudo()
        IOPMAssertionRelease(energia)
        if let a = atividade { ProcessInfo.processInfo.endActivity(a); atividade = nil }
        log("desconectado")
        // Fechou a janela: bloqueia ja. Queda: espera, para quem reconectar achar tudo como estava.
        saidaTela += 1
        let s = saidaTela
        let jaGuardou = saiuDeProposito
        if jaGuardou { guardarMac(s) {} }
        fila.asyncAfter(deadline: .now() + ESPERA_QUEDA) { [weak self] in
            guard let self, s == self.saidaTela, self.cliente == nil else { return }
            // Ja bloqueou ao fechar. Bloquear de novo derrubaria quem entrou depois, por outro programa ou sentado no Mac.
            if jaGuardou { self.telaVirtual = nil; return }
            self.guardarMac(s) { self.telaVirtual = nil }
        }
        mostrarPronto()
    }

    /// Bloqueia primeiro e so depois devolve a imagem ao monitor, para nada aparecer nele no meio.
    private func guardarMac(_ s: Int, _ depois: @escaping () -> Void) {
        guard querBloquear else { devolverMonitor(); depois(); return }
        Privacidade.bloquear(fila) { [weak self] ok in
            log("mac bloqueado ao desconectar: \(ok ? "sim" : "nao")")
            guard let self, s == self.saidaTela, self.cliente == nil else { return }
            if ok { Pendencia.limpar() }
            self.devolverMonitor()
            depois()
        }
    }

    private func devolverMonitor() {
        guard apagado else { return }
        apagado = false
        Privacidade.acender()
        log("monitor aceso")
    }

    /// O macOS avisa antes e depois de cada mudanca nas telas.
    func telasMudaram() {
        fila.async { [self] in
            guard cliente != nil, telaVirtual != nil, !retomando else { return }
            if !video.segurando { mudouEm = ProcessInfo.processInfo.systemUptime }
            video.segurando = true
            avisoTela += 1
            let a = avisoTela
            // Os avisos vem em rajada: age quando ela para.
            fila.asyncAfter(deadline: .now() + 0.15) { if a == self.avisoTela { self.conferirMesa() } }
        }
    }

    /// Ligar ou desligar o monitor do Mac faz o macOS por a mesa nele, e a nossa tela vira a segunda, em outra resolucao.
    private func conferirMesa() {
        guard cliente != nil, let t = telaVirtual else { video.segurando = false; video.telaCerta = nil; return }
        guard !retomando else { return }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        let agora = ids.prefix(Int(n)).sorted()
        if agora != monitores { monitores = agora; retomadas = 0; log("monitores ligados: \(agora.count) na mesa: \(t.naMesa)") }
        if t.naMesa {
            video.telaCerta = t.displayID
            if video.segurando { voltarImagem("sem mexer") }
            return
        }
        // Desiste se o macOS nao aceitar: melhor a imagem errada do que parada.
        guard retomadas < 5 else {
            video.telaCerta = nil
            if video.segurando { voltarImagem("desistiu") }
            return
        }
        if !video.segurando { mudouEm = ProcessInfo.processInfo.systemUptime; video.segurando = true }
        retomadas += 1; retomando = true
        let s = saidaTela
        DispatchQueue.main.async {
            let ok = t.assumirMesa()
            func ver(_ vez: Int) {
                guard s == self.saidaTela, self.cliente != nil else { self.retomando = false; self.video.segurando = false; return }
                if !t.naMesa && vez < 30 { self.fila.asyncAfter(deadline: .now() + 0.05) { ver(vez + 1) }; return }
                self.retomando = false
                if t.naMesa { self.video.telaCerta = t.displayID; self.voltarImagem("retomada") }
                else { log("mesa nao voltou: aceitou=\(ok) tentativa=\(self.retomadas)"); self.fila.asyncAfter(deadline: .now() + 0.3) { self.conferirMesa() } }
            }
            self.fila.async { ver(0) }
        }
    }

    private func voltarImagem(_ como: String) {
        manterApagado()
        video.segurando = false
        video.iniciar()
        log("mesa: \(como) em \(Int((ProcessInfo.processInfo.systemUptime - mudouEm) * 1000))ms")
    }

    /// Repete a cada segundo: trocar de resolucao ou acordar o monitor desfaz o preto.
    private func manterApagado() {
        guard querApagar, cliente != nil || apagado else { return }
        let n = Privacidade.apagar(menos: telaVirtual?.displayID)
        if !apagado && n > 0 { apagado = true; log("monitor apagado: \(n)") }
    }

    private func pacote(_ tipo: UInt8, _ d: Data) -> Data {
        var p = Data(capacity: d.count + 5)
        p.append(tipo); p.põe(UInt32(d.count)); p.append(d)
        return p
    }

    private func enviar(_ tipo: UInt8, _ d: Data) {
        guard let c = cliente else { return }
        c.send(content: pacote(tipo, d), completion: .contentProcessed { e in if e != nil { c.cancel() } })
    }

    private func enviarImagem(_ tipo: UInt8, _ d: Data) {
        guard cliente != nil else { return }
        imagens.append(pacote(tipo, d))
        escoar()
    }
    private func escoar() {
        guard !saindo, let c = cliente, !imagens.isEmpty else { return }
        saindo = true
        c.send(content: imagens.removeFirst(), completion: .contentProcessed { [weak self, weak c] e in
            guard let self, let c else { return }
            if e != nil { c.cancel(); return }
            guard c === self.cliente else { return }
            self.saindo = false
            self.escoar()
        })
    }

    /// Alguem conectado agora? Quem chama e o menu, na linha principal.

    private func ajustarQualidade() {
        guard cliente != nil else { return }
        defer { pulados = 0; mandados = 0; entregues = 0; atrasos.removeAll(keepingCapacity: true) }
        // Quadro que saiu e nao foi confirmado tambem conta: e o primeiro sinal de rede travada.
        let agora = ProcessInfo.processInfo.systemUptime
        var pior = atrasos.isEmpty ? 0 : atrasos.reduce(0, +) / Double(atrasos.count)
        if let s = saidas.first { pior = max(pior, agora - s.quando) }
        pico = max(entregues, pico * 9 / 10)
        if sondando { return }
        // Faz tempo que nao se ve a rede vazia: esvazia por um instante e mede de novo.
        // Se algum quadro passou quase sem fila, ele ja mostrou o normal da rede, e nao e preciso segurar a imagem.
        if agora - baseVista > 10 && !atrasos.isEmpty {
            if menorRecente < menorAtraso + 0.015 { menorAtraso = menorRecente; baseVista = agora; menorRecente = 1 }
            else { sondando = true; sozinho = false; return }
        }
        let folga = pior - menorAtraso, fora = menorAtraso > DE_FORA
        let calma = folga < 0.025 && mandados * 32 < video.bitrate / 4
        if fora, capacidade > 0 {
            // Rede de fora ja medida: nunca passa do que ela mostrou entregar. Com a tela calma, descansa na metade disso, para a proxima troca sair leve.
            let teto = max(6_000_000, Int(capacidade * 0.8)), descanso = min(video.limite, max(6_000_000, Int(min(capacidade, 200_000_000) * 0.4)))
            if video.bitrate > teto { video.mudarBitrate(max(teto, video.bitrate * 85 / 100)); return }
            if calma, pulados == 0 { // quadro pulado e rede cheia, e nao calma
                if video.bitrate > descanso { video.mudarBitrate(max(descanso, video.bitrate * 93 / 100)) }
                else if agora - ultimaQueda > 2 { video.mudarBitrate(min(descanso, video.bitrate * 120 / 100)) }
                return
            }
            if folga < 0.025, pulados == 0, video.bitrate >= teto { return }
        } else if fora, calma, video.bitrate > 6_000_000 {
            video.mudarBitrate(max(6_000_000, video.bitrate * 93 / 100))
            return
        }
        if folga > 0.06 || pulados > 2 {
            // Desce para perto do que a rede de fato entregou, no maximo a cada 0,4 s.
            guard agora - ultimaQueda > 0.4 else { return }
            // Uma travada isolada (pacote perdido) corta pouco; fila que continua cheia corta bastante.
            quedas = agora - ultimaQueda < 0.9 ? quedas + 1 : 0
            if quedas == 0 { antesDaQueda = video.bitrate }
            // Fila que nao esvazia: o que chegou do outro lado e o que cabe.
            else if capacidade > 0 { capacidade = min(capacidade, max(3_000_000, Double(pico) * 32 * 1.2)) }
            ultimaQueda = agora
            video.mudarBitrate(quedas == 0 ? video.bitrate * 85 / 100 : min(video.bitrate, max(video.bitrate * 60 / 100, pico * 32 * 8 / 10)))
        } else if folga < 0.025, agora - ultimaQueda > 0.7 {
            // Volta depressa ate perto de onde estava; dali em diante, so sobe se a rede for de casa ou se o limite estiver em uso.
            if video.bitrate < antesDaQueda * (quedas == 0 ? 95 : 70) / 100 { video.mudarBitrate(video.bitrate * 108 / 100) }
            else if !fora && pior < 0.03 || mandados * 32 > video.bitrate / 2 { video.mudarBitrate(video.bitrate * 105 / 100) }
        }
    }

    /// Manda o desenho do cursor quando ele muda: [ponto x][ponto y] (2 bytes cada) + PNG.
    private func verCursor() {
        guard cliente != nil else { return }
        DispatchQueue.main.async {
            guard let c = NSCursor.currentSystem else { return }
            let w = Int(c.image.size.width), h = Int(c.image.size.height)
            guard w > 0, h > 0, w <= 256, h <= 256,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            c.image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = rep.representation(using: .png, properties: [:]) else { return }
            let x = UInt16(max(0, c.hotSpot.x)), y = UInt16(max(0, c.hotSpot.y))
            let d = Data([UInt8(x >> 8), UInt8(x & 255), UInt8(y >> 8), UInt8(y & 255)]) + png
            self.fila.async { if d != self.ultimoCursor { self.ultimoCursor = d; self.enviar(Msg.cursor, d); log("cursor \(w)x\(h)") } }
        }
    }

    private func verTextoCopiado() {
        guard cliente != nil else { return }
        let pb = NSPasteboard.general
        guard pb.changeCount != mudancaTexto else { return }
        mudancaTexto = pb.changeCount
        guard querCopiar else { return } // area de transferencia desligada: nada do que copiarem aqui sai do Mac
        // Gerenciadores de senha marcam o que nao deve ser espalhado.
        if pb.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) == true { return }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { arquivos.oferecer(urls); return }
        if let d = Imagens.copiada(em: pb) { arquivos.oferecerImagem(d); return }
        if let t = pb.string(forType: .string), t.utf8.count < 4_000_000 { enviar(Msg.textoMac, Data(t.utf8)) }
    }
}

// MARK: - App da barra de menus

final class App: NSObject, NSApplicationDelegate {
    private let servidor = Servidor()
    private var item: NSStatusItem!
    private let menu = MenuDoMac()
    private var desligando = false, sinais: [DispatchSourceSignal] = []
    private let boasVindas = JanelaBoasVindas(), ajustes = JanelaAjustes()
    /// Quem esta longe perderia o acesso: o app so volta quando alguem o abre no Mac ou o Mac reinicia.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        #if !TESTE
        if menu.estado == .conectado && !desligando {
            let a = NSAlert()
            a.messageText = Idioma.menu("Sair e cortar o acesso remoto?")
            a.informativeText = Idioma.menu("Há alguém conectado. Para voltar a conectar, será preciso abrir o app neste Mac.")
            a.addButton(withTitle: Idioma.menu("Cancelar"))
            a.addButton(withTitle: Idioma.menu("Sair")).hasDestructiveAction = true
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        #endif
        return .terminateNow
    }
    private static let chaveDesligado = "acessoDesligado"
    /// A chave do menu. Fica como a pessoa deixou, mesmo se o app ou o Mac reiniciar.
    private func ligar(_ sim: Bool) {
        if !sim && menu.estado == .conectado {
            menu.menu.cancelTracking()
            let a = NSAlert()
            a.messageText = Idioma.menu("Desligar o acesso remoto?")
            a.informativeText = Idioma.menu("Há alguém conectado. A sessão será encerrada, e só dá para ligar de novo neste Mac.")
            a.addButton(withTitle: Idioma.menu("Cancelar"))
            a.addButton(withTitle: Idioma.menu("Desligar")).hasDestructiveAction = true
            DispatchQueue.main.async { [self] in // depois de o menu fechar
                NSApp.activate(ignoringOtherApps: true)
                if a.runModal() == .alertSecondButtonReturn { aplicar(false) } else { menu.atualizar() }
            }
            return
        }
        aplicar(sim)
    }
    private func aplicar(_ sim: Bool) {
        UserDefaults.standard.set(!sim, forKey: Self.chaveDesligado)
        menu.ligado = sim
        servidor.permitir(sim)
    }
    static func simbolo(_ e: Estado) -> String {
        switch e {
        case .conectado: "rectangle.fill.on.rectangle.fill"
        case .desligado: "rectangle.on.rectangle.slash"
        default: "rectangle.on.rectangle"
        }
    }
    /// Com alguem conectado o icone fica cheio, e desligado fica riscado: da para ver sem abrir o menu.
    private func mostrar(_ e: Estado) {
        menu.estado = e
        item.button?.image = NSImage(systemSymbolName: Self.simbolo(e), accessibilityDescription: "Command Remote Desktop")
    }

    private func aoSinal(_ s: Int32, _ f: @escaping () -> Void) {
        signal(s, SIG_IGN)
        let o = DispatchSource.makeSignalSource(signal: s, queue: .main)
        o.setEventHandler(handler: f)
        o.resume()
        sinais.append(o)
    }

    private func avisarSaida() {
        guard desligando else { servidor.bloquearAoSair(); return } // ao reiniciar, a sessao acaba de qualquer jeito
        desligando = false
        servidor.despedir() // sem texto: quem mandou reiniciar ja sabe
    }

    /// Clique no icone do Dock.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { configurar(); return false }
    private func configurar() { ajustes.abrir(menu.permitido() ? .conexao : .ajustes) }

    func applicationWillTerminate(_ n: Notification) { avisarSaida() }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.aoConfigurar = { [unowned self] in configurar() }
        menu.aoLigar = { [unowned self] sim in ligar(sim) }
        menu.aoSair = { NSApp.terminate(nil) }
        Dock.aplicar()
        NSApp.mainMenu = atalhosDaJanela()
        item.menu = menu.menu
        mostrar(.iniciando)
        #if !TESTE
        boasVindas.abrirSePreciso()
        #endif
        log("tela=\(CGPreflightScreenCaptureAccess()) acessibilidade=\(AXIsProcessTrusted())")
        servidor.aoMudar = { e in DispatchQueue.main.async { self.mostrar(e) } }
        #if !TESTE
        if UserDefaults.standard.bool(forKey: Self.chaveDesligado) { menu.ligado = false; servidor.permitir(false) }
        #endif
        servidor.iniciar()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [unowned self] _ in log("o Mac vai desligar ou reiniciar"); desligando = true }
        aoSinal(SIGTERM) { [unowned self] in avisarSaida(); exit(1) }
        #if TESTE
        aoSinal(SIGUSR1) { [unowned self] in desligando = true }
        var aberto = true; aoSinal(SIGINFO) { [unowned self] in aberto.toggle(); servidor.permitir(aberto) }
        aoSinal(SIGUSR2) { NSApp.terminate(nil) }
        #endif
    }
}

#if !TESTE
if Servico.assumir() { exit(0) }
Servico.apararRegistro()
#endif
let app = NSApplication.shared
#if TESTE // CommandRemote trava <pasta>: um arquivo que nunca abre nao pode parar quem chama
if let i = CommandLine.arguments.firstIndex(of: "trava") {
    let pasta = CommandLine.arguments[i + 1], fila = DispatchQueue(label: "teste"), espera = DispatchSemaphore(value: 0)
    var saiu: [UInt8] = [], bytes = 0, oferta: UInt32 = 0
    let t = Transferencias { tipo, d in fila.async { saiu.append(tipo); if tipo == Msg.arqDadosMac { bytes += d.count - 4 }; if tipo == Msg.arqOferta { oferta = (try! JSONDecoder().decode(ListaArq.self, from: d)).id }; if tipo == Msg.arqOferta || tipo == Msg.arqFimMac { espera.signal() } } }
    func pedir(_ nome: String) -> DispatchTimeoutResult {
        t.oferecer([URL(fileURLWithPath: pasta + "/" + nome)]); _ = espera.wait(timeout: .now() + 3)
        if nome == "preso.txt" { unlink(pasta + "/" + nome); mkfifo(pasta + "/" + nome, 0o600) } // abrir para ler fica esperando para sempre
        var d = Data(); d.põe(oferta); t.tratar(Msg.arqPedir, d)
        return espera.wait(timeout: .now() + 2)
    }
    print("arquivo normal:", pedir("bom.txt") == .success, "bytes", bytes)
    let antes = Date(); let presa = pedir("preso.txt") == .timedOut
    var livre = false; fila.sync { livre = true }
    let rapido = Date().timeIntervalSince(antes) < 6
    print("arquivo preso:", presa, "fila principal livre:", livre, "tempo", rapido)
    exit(bytes > 0 && presa && livre && rapido ? 0 : 1)
}
// CommandRemote telas <pasta>: desenha a janela de ajustes em arquivos, sem mostrar nada na tela
if let i = CommandLine.arguments.firstIndex(of: "telas") {
    let pasta = CommandLine.arguments[i + 1], s = Situacao(.sozinho)
    let (j, c) = JanelaAjustes.montar(s)
    for (nome, e) in [("ligado", Estado.pronto), ("desligado", .desligado)] {
        let m = MenuDoMac(); m.permitido = { true }; m.ligado = e != .desligado; m.estado = e
        let w = NSWindow(contentRect: m.alto.frame, styleMask: [.borderless], backing: .buffered, defer: false), v = m.alto
        w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = .darkGray; w.contentView = v
        RunLoop.main.run(until: Date() + 0.5); v.layoutSubtreeIfNeeded()
        let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(pasta)/menu-\(nome).png"))
    }
    for escuro in [true, false] {
        j.appearance = NSAppearance(named: escuro ? .darkAqua : .aqua)
        for a in JanelaAjustes.Aba.allCases {
            c.selectedTabViewItemIndex = a.rawValue
            RunLoop.main.run(until: Date() + 1.2)
            let v = j.contentView!.superview!; v.layoutSubtreeIfNeeded()
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
            try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(pasta)/\(Idioma.sistema)-\(a)-\(escuro ? "escuro" : "claro").png"))
            print(a, escuro, v.bounds.size)
        }
    }
    exit(0)
}
// CommandRemote unidades: o que nao precisa de tela nem de rede
if CommandLine.arguments.contains("unidades") {
    var ruins = 0
    func confere(_ nome: String, _ ok: Bool) { if !ok { ruins += 1; print("ERRO", nome) } }
    Pendencia.limpar(); confere("sem marca", !Pendencia.existe)
    Pendencia.marcar(); confere("com marca", Pendencia.existe)
    Pendencia.limpar(); confere("marca limpa", !Pendencia.existe)
    try! "outra vez que o Mac ligou".write(to: Pendencia.onde, atomically: true, encoding: .utf8)
    confere("marca de antes de reiniciar", !Pendencia.existe)
    confere("marca velha some", !FileManager.default.fileExists(atPath: Pendencia.onde.path))
    confere("protocolo antigo", Protocolo.de([:]) == 1 && Protocolo.de(["protocolo": "x"]) == 1)
    confere("protocolo novo", Protocolo.de(["protocolo": "7"]) == 7)
    // O mesmo certificado tem de dar o mesmo codigo no Windows: ver testes/CodigoTestes.cs.
    confere("codigo", Identidade.codigo(de: Data("abc".utf8)) == "RBW3-FHWH-299Y-NJC3")
    func ip(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> Bool { deRedePropria(a << 24 | b << 16 | c << 8 | d) }
    confere("redes proprias", ip(10, 0, 0, 1) && ip(172, 16, 0, 1) && ip(172, 31, 9, 9) && ip(192, 168, 1, 1) && ip(100, 64, 0, 1) && ip(100, 127, 0, 1) && ip(127, 0, 0, 1))
    confere("internet", !ip(8, 8, 8, 8) && !ip(172, 32, 0, 1) && !ip(100, 128, 0, 1) && !ip(192, 169, 0, 1))
    let m = MenuDoMac(); var liberado = true
    m.permitido = { liberado }
    func situacao(_ e: Estado) -> String { m.estado = e; m.menuNeedsUpdate(m.menu); return m.alto.situacao.stringValue }
    confere("menu pronto", situacao(.pronto) == Idioma.menu("Pronto para conectar") && m.alto.chave.ligada)
    liberado = false; confere("menu sem permissao", situacao(.pronto) == Idioma.menu("Falta liberar permissões"))
    confere("menu conectado", situacao(.conectado) == Idioma.menu("Conectado"))
    confere("menu sem rede", situacao(.semRede) == Idioma.menu("Sem rede"))
    confere("menu esperando", situacao(.chaves) == Idioma.menu("Esperando o Mac liberar as chaves..."))
    m.ligado = false; confere("menu desligado", situacao(.desligado) == Idioma.menu("Acesso remoto desligado") && !m.alto.chave.ligada)
    var pediu: Bool?; m.aoLigar = { pediu = $0 }; m.alto.chave.performClick(nil); confere("chave do menu", pediu == true)
    confere("icones da barra", [Estado.pronto, .conectado, .desligado].allSatisfy { NSImage(systemSymbolName: App.simbolo($0), accessibilityDescription: nil) != nil })
    confere("atalhos do menu", m.menu.items.filter { !$0.keyEquivalent.isEmpty }.map { $0.keyEquivalent } == [",", "q"] && m.menu.items.allSatisfy { $0.keyEquivalent.isEmpty || $0.keyEquivalentModifierMask == .command })
    confere("atalhos da janela", atalhosDaJanela().items[0].submenu!.items.map(\.keyEquivalent) == ["c", "w"])
    confere("dock", Dock.politica(boasVindas: false, ocultar: true) == .accessory && Dock.politica(boasVindas: true, ocultar: true) == .regular && Dock.politica(boasVindas: false, ocultar: false) == .regular)
    confere("idioma", Idioma.preferido(["pt-BR", "en"]) == "pt" && Idioma.preferido(["fr-FR", "es-419", "en"]) == "es" && Idioma.preferido(["en-US"]) == "en" && Idioma.preferido(["fr-FR"]) == "en" && Idioma.preferido([]) == "en")
    for t in ["Conexão", "Ajustes", "Sobre", "Permissões", "Janela", "Ocultar o ícone do Dock", "O app fica só na barra de menus.", "Já ligou a chave da tela? O macOS só confirma depois de reabrir o app.", "Sem ninguém por perto", "Idioma", "Segue o idioma do Mac.", "Trocar", "Mostrar o registro no Finder", "O que o app anotou, para descobrir problemas.", "Permitir conexões", "Acesso remoto desligado", "O acesso remoto foi desligado neste Mac.", "Desligar o acesso remoto?", "Há alguém conectado. A sessão será encerrada, e só dá para ligar de novo neste Mac.", "Desligar", "Fechar", "Versão", "Falta liberar permissões", "Pronto para conectar"] { confere("traducao de \(t)", Idioma.textos[t] != nil) }
    print("unidades testadas, erros: \(ruins)")
    exit(ruins == 0 ? 0 : 1)
}
#endif
#if TESTE // CommandRemote letras: digita tudo num campo de texto proprio, sem tocar no teclado do sistema
if CommandLine.arguments.contains("letras") {
    let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
    let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
    w.contentView = v; v.isRichText = false; v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false
    let e = Entrada()
    e.letras = Letras(tipoTeclado: e.tipoTeclado)
    // Letra simples: o que o evento carrega. Acento + letra: o que o campo de texto do macOS monta.
    var eventos: [NSEvent] = []
    e.desvio = { c in if c.type == .keyDown, let n = NSEvent(cgEvent: c) { eventos.append(n) } }
    var ruins = 0
    e.bloqueada = { false }
    for shift in [false, true] {
        if shift { e.tecla(56, true) } // com o Shift do Windows apertado tem de dar no mesmo
        for l in (32...126).map { UInt16($0) } + Array("áéíóúàâêôãõçñüÁÉÍÓÚÀÂÊÔÃÕÇÑÜ€£ß".utf16) {
            v.string = ""; eventos = []
            e.letra(44, [l]); e.teclaDoWindows(44, false)
            if eventos.count == 1 { v.string = eventos[0].characters ?? "" } else { eventos.forEach { v.keyDown(with: $0) } }
            let quer = String(utf16CodeUnits: [l], count: 1)
            if v.string != quer { ruins += 1; print("ERRO shift=\(shift) quer [\(quer)] saiu [\(v.string)]") }
        }
    }
    // A tecla Globo (fn) presa no Mac nao pode ir junto: Globo + A vai para o Dock. As setas levam essa marca de fabrica.
    e.teclaDoWindows(56, false)
    var marcas: [CGEventFlags] = []
    e.desvio = { c in marcas.append(c.flags) }
    e.tecla(123, true); e.tecla(123, false)
    if !marcas.allSatisfy({ $0.contains(.maskSecondaryFn) }) { ruins += 1; print("ERRO seta sem a marca") }
    marcas = []
    e.letra(0, [97]); e.teclaDoWindows(0, false); e.letra(0, [65]); e.teclaDoWindows(0, false)
    e.tecla(36, true); e.tecla(36, false); e.mover(9, 9); e.roda(0, 1)
    if marcas.contains(where: { $0.contains(.maskSecondaryFn) }) { ruins += 1; print("ERRO tecla Globo foi junto") }
    if marcas.last!.rawValue & Entrada.lados.values.reduce(0, |) != 0 { ruins += 1; print("ERRO modificador preso foi junto") }
    e.desvio = { c in if c.type == .keyDown, let n = NSEvent(cgEvent: c) { eventos.append(n) } }
    print("letras testadas, erros: \(ruins)")
    // Como na tela bloqueada: Shift segurado e repetido nao pode aparecer, e a senha tem de sair inteira.
    e.teclaDoWindows(56, false)
    var tipos: [CGEventType] = []; var texto = ""
    e.desvio = { c in tipos.append(c.type); if c.type == .keyDown, let n = NSEvent(cgEvent: c) { texto += n.characters ?? "" ; if !n.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty { ruins += 1; print("ERRO modificador") } } }
    e.bloqueada = { true }
    let senha = "Ab/;[]'\"?~^c@9ã"
    e.senhaDoLogin = Array(senha.utf16)
    for _ in 0..<8 { e.teclaDoWindows(56, true) }
    for l in senha.utf16 { e.letra(44, [l]); e.teclaDoWindows(44, false) }
    e.teclaDoWindows(56, false)
    if texto != senha || tipos.contains(.flagsChanged) { ruins += 1; print("ERRO bloqueada [\(texto)]") }
    e.teclaDoWindows(36, true); e.teclaDoWindows(36, false)
    texto = ""; tipos = []
    /// Espera acontecer, e nao um tempo fixo: numa maquina lenta o fixo acaba antes.
    func esperar(_ s: Double, _ ate: () -> Bool) { let fim = Date() + s; while !ate() && Date() < fim { RunLoop.main.run(until: Date() + 0.05) } }
    var acabou = false
    e.desbloquear(.main, { true }) { acabou = true }
    e.letra(44, [120]) // o que a pessoa digitar no meio nao pode se misturar
    esperar(60) { acabou }
    if !acabou { ruins += 1; print("ERRO automatico nao acabou") }
    let veio = texto.filter({ $0 != "\u{7F}" }), apagou = texto.components(separatedBy: "\r").dropFirst().first?.prefix(while: { $0 == "\u{7F}" }).count ?? 0
    if veio != senha + "\r" + senha + "\r" || apagou <= senha.utf16.count || tipos.contains(.flagsChanged) { ruins += 1; print("ERRO automatico \(texto.debugDescription)") }
    // Destravou na primeira: nao pode digitar de novo na mesa aberta.
    texto = ""; var enters = 0, fins = 0
    let anterior = e.desvio!
    e.desvio = { c in anterior(c); if c.type == .keyDown, c.getIntegerValueField(.keyboardEventKeycode) == 36 { enters += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { e.bloqueada = { false } } } }
    let t0 = Date(); var levou = 0.0
    e.desbloquear(.main, { true }) { fins += 1; levou = Date().timeIntervalSince(t0) }
    esperar(30) { fins > 0 }
    RunLoop.main.run(until: Date() + 1) // e nada mais pode vir depois
    if enters != 1 || fins != 1 || texto.filter({ $0 != "\u{7F}" }) != senha + "\r" { ruins += 1; print("ERRO rapido enters=\(enters) fins=\(fins)") }
    print("rapido: \(Int(levou * 1000))ms")
    print("bloqueada testada, erros: \(ruins)")
    exit(ruins == 0 ? 0 : 1)
}
#endif
let delegado = App()
app.delegate = delegado
app.setActivationPolicy(.accessory)
app.run()
