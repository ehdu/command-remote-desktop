// Testes que rodam dentro da copia de teste. Chamados por testar.sh; nada disto vai para o app de verdade.
#if TESTE
import AppKit

/// Uma rede de mentira, com relogio de mentira: segundos de imagem passam num instante e dao sempre o mesmo resultado.
private final class RedeSimulada {
    let r = Ritmo(); var agora = 1000.0, bitrate = 20_000_000, limite = BITRATE_MAX
    var cabe: Double, ida: Double, parada = false // bits por segundo; segundos de ida e volta
    private var livre = 0.0, chegadas: [Double] = [], ajuste = 1000.25, quadros = 0
    private(set) var enviados = 0, atraso = 0.0, media = 0
    init(_ cabe: Double, _ ida: Double) { self.cabe = cabe; self.ida = ida; r.agora = { [unowned self] in agora }; r.recomecar() }
    /// Roda e mede so este trecho. `cheio`: quanto do bitrate a imagem usa (1 = tela mudando sem parar).
    func rodar(_ segundos: Double, cheio: Double = 1) {
        var soma = 0.0, voltas = 0; enviados = 0; atraso = 0
        for _ in 0..<Int(segundos * 60) {
            // Cada confirmacao chega na sua hora, e nao so na hora do proximo quadro. Rede parada atrasa, mas nao perde nada.
            let antes = agora, quadro = antes + 1.0 / 60
            while !parada, let c = chegadas.first, c <= quadro { chegadas.removeFirst(); agora = max(agora, c); r.confirmado() }
            agora = quadro; quadros += 1
            if r.podeEnviar(esperandoSair: false) {
                // A cada 2 s, uma troca de janela: quadro bem maior.
                let b = max(200, Int(Double(bitrate) / 480 * cheio * (quadros % 120 < 2 ? 6 : 1))); r.saiu(b); enviados += 1
                livre = max(livre, agora) + Double(b) * 8 / cabe
                chegadas.append(livre + ida); atraso = max(atraso, livre + ida - agora)
            }
            if agora >= ajuste { ajuste += 0.25; if let n = r.ajustar(bitrate: bitrate, limite: limite) { bitrate = min(max(n, BITRATE_MIN), limite) } }
            soma += Double(bitrate); voltas += 1
        }
        media = Int(soma / Double(voltas))
    }
    func mostrar(_ nome: String) { print("rede \(nome): \(media / 1000)k, \(enviados) quadros, atraso ate \(Int(atraso * 1000))ms") }
}

private func testarSaida(_ confere: (String, Bool) -> Void) {
    func sai(_ entra: String) -> String {
        var f = FilaDeSaida(), s = ""
        for c in entra { if c.isNumber { f.imagem(Data(String(c).utf8)) } else { f.arquivo(Data(String(c).utf8)) } }
        while let p = f.tirar() { s += String(decoding: p, as: UTF8.self) }
        return s
    }
    confere("imagem passa na frente dos arquivos", sai("ab12") == "12ab")
    confere("muita imagem nao para a copia", sai("ab123456789") == "1234a5678b9")
    /// Copia de 20 s por uma rede de mentira: quanto a fila atrasa os outros, em segundos, e quanto da rede foi usado.
    func copiar(_ cabe: Double, _ ida: Double) -> (fila: Double, uso: Double, tamanho: Int) {
        let p = Pedacos(); var voo: [Double] = [], agora = 0.0, livre = 0.0, bits = 0.0, fila = 0.0
        while agora < 20 {
            while voo.count < Pedacos.janela {
                let b = Double(p.tamanho * 8); p.saiu(agora)
                livre = max(livre, agora) + b / cabe; voo.append(livre + ida)
                if agora > 10 { bits += b; fila = max(fila, livre - agora) }
            }
            agora = voo.removeFirst(); p.chegou(agora)
        }
        return (fila, bits / 10 / cabe, p.tamanho)
    }
    let lenta = copiar(10e6, 0.04), fora = copiar(50e6, 0.013), casa = copiar(900e6, 0.002)
    confere("rede lenta usa pedacos pequenos", lenta.fila < 0.1 && lenta.uso > 0.9)
    confere("copia de fora nao atrasa o mouse", fora.fila < 0.06 && fora.uso > 0.9)
    confere("rede de casa usa o maior pedaco", casa.tamanho == Pedacos.maior && casa.uso > 0.9)
}

/// Copia interrompida nao deixa pedaco no disco, e as velhas somem sem reabrir o app.
private func testarLimpeza(_ confere: (String, Bool) -> Void) {
    let t = Transferencias { _, _ in }, fm = FileManager.default
    defer { try? fm.removeItem(at: t.raiz) }
    func pastas() -> [String] { t.esperar(); return ((try? fm.contentsOfDirectory(atPath: t.raiz.path)) ?? []).filter { $0 != "espera" } }
    func id(_ n: UInt32) -> Data { var d = Data(); d.põe(n); return d }
    func comecar(_ n: UInt32) { t.tratar(Msg.arqInicio, try! JSONEncoder().encode(ListaArq(id: n, itens: [ItemArq(nome: "a.bin", tam: 10, pasta: false)]))); t.tratar(Msg.arqDados, id(n) + Data(count: 4)) }
    func inteira(_ n: UInt32) { comecar(n); t.tratar(Msg.arqDados, id(n) + Data(count: 6)); t.tratar(Msg.arqFim, id(n)) }
    comecar(1); confere("copia andando tem pasta", pastas().count == 1)
    t.limpar(.now + 90000); confere("limpeza nao mexe na copia que esta vindo", pastas().count == 1)
    t.parar(); confere("queda no meio da copia nao deixa pedaco", pastas().isEmpty)
    comecar(2); t.tratar(Msg.arqCancelar, Data()); confere("cancelar nao deixa pedaco", pastas().isEmpty)
    comecar(3); t.tratar(Msg.arqFim, id(3)); confere("copia incompleta nao deixa pedaco", pastas().isEmpty)
    comecar(4); comecar(5); confere("copia nova descarta a que parou", pastas().count == 1); t.parar()
    inteira(6); let primeira = pastas(); inteira(7); confere("copias inteiras ficam", primeira.count == 1 && pastas().count == 2)
    t.limpar(.now + 1800); confere("recentes ficam", pastas().count == 2)
    t.limpar(.now + 7200); confere("so a ultima ainda pode ser colada", pastas().count == 1 && pastas() != primeira)
    t.limpar(.now + 90000); confere("depois de um dia, nem ela", pastas().isEmpty)
}

private func testarLugar(_ confere: (String, Bool) -> Void) {
    typealias L = MenuColar.Lugar
    let eu = AXUIElementCreateApplication(getpid()), outro = AXUIElementCreateApplication(1), novo = AXUIElementCreateSystemWide()
    let a = L(programa: 9, papel: "AXGroup", id: "lista", titulo: "", janela: "Downloads", finder: true, elemento: eu, dona: eu)
    func com(_ f: (inout L) -> Void) -> L { var b = a; b.elemento = novo; f(&b); return b }
    confere("elemento refeito na mesma janela", MenuColar.mesmo(a, com { _ in }))
    confere("outra pasta no Finder", !MenuColar.mesmo(a, com { $0.janela = "Mesa"; $0.elemento = eu }))
    confere("outra janela com o mesmo nome", !MenuColar.mesmo(a, com { $0.dona = outro }))
    confere("outro programa", !MenuColar.mesmo(a, com { $0.programa = 8 }))
    confere("outro campo da janela", !MenuColar.mesmo(a, com { $0.id = "busca" }))
    confere("um menu na frente", !MenuColar.mesmo(a, com { $0.papel = "AXMenuItem" }))
    var b = a, c = a; b.finder = false; c.finder = false; c.janela = "(1) Correio"
    confere("titulo que muda sozinho fora do Finder", MenuColar.mesmo(b, c))
}

/// O Windows muda o teto no meio da sessao, quando a rede piora ou melhora.
private func testarLimite(_ confere: (String, Bool) -> Void) {
    let v = Video(fila: DispatchQueue(label: "teste"))
    v.mudarLimite(6, comecar: true); confere("comeca dentro do limite", v.bitrate == 6_000_000)
    v.mudarLimite(80, comecar: true); confere("comeca no valor inicial", v.bitrate == 20_000_000)
    v.mudarBitrate(3_000_000); v.mudarLimite(12); confere("baixar o limite nao sobe a qualidade", v.bitrate == 3_000_000)
    v.mudarLimite(2); confere("limite menor vale na hora", v.bitrate == 2_000_000)
    v.mudarLimite(80); v.mudarBitrate(50_000_000); v.mudarLimite(80); confere("subir o limite nao derruba a qualidade", v.bitrate == 50_000_000)
}

private func testarRitmo(_ confere: (String, Bool) -> Void) {
    let casa = RedeSimulada(1e9, 0.002)
    casa.rodar(30); casa.rodar(10); casa.mostrar("de casa")
    confere("rede de casa chega na qualidade maxima", casa.media > 75_000_000 && casa.enviados > 570)
    let limitada = RedeSimulada(1e9, 0.002); limitada.limite = 25_000_000
    limitada.rodar(30); confere("respeita o limite escolhido", limitada.bitrate <= 25_000_000 && limitada.media > 20_000_000)
    let lenta = RedeSimulada(10e6, 0.04)
    lenta.rodar(30); lenta.rodar(20); lenta.mostrar("lenta")
    confere("rede lenta: cabe nela e nao atrasa", lenta.media > 4_000_000 && lenta.media < 11_000_000 && lenta.atraso < 0.3 && lenta.enviados > 600)
    let piora = RedeSimulada(200e6, 0.03)
    piora.rodar(20); piora.cabe = 8e6; piora.rodar(1); piora.rodar(1); piora.mostrar("logo depois de piorar")
    confere("rede que piora: reage em um segundo", piora.media < 50_000_000)
    confere("rede que piora: nao empilha quadros", piora.atraso < 1)
    piora.rodar(10); piora.rodar(10); piora.mostrar("que piorou")
    confere("rede que piora: a qualidade desce", piora.media < 9_000_000 && piora.atraso < 0.3 && piora.enviados > 300)
    piora.cabe = 1e9; piora.ida = 0.002; piora.rodar(40); piora.rodar(5); piora.mostrar("que melhorou")
    confere("rede que melhora: a qualidade volta", piora.media > 60_000_000)
    let calma = RedeSimulada(100e6, 0.03)
    calma.rodar(20); calma.rodar(5); let ocupada = calma.media; calma.mostrar("de fora, tela cheia"); calma.rodar(20, cheio: 0.01); calma.rodar(5, cheio: 0.01); calma.mostrar("de fora, tela calma")
    confere("de fora, com a tela calma, descansa numa qualidade menor", calma.media < ocupada * 85 / 100 && calma.media >= 6_000_000)
    let muda = RedeSimulada(100e6, 0.02)
    muda.rodar(10); muda.parada = true; muda.rodar(2); muda.rodar(4); let parou = muda.enviados
    muda.rodar(4); let voltou = muda.enviados; muda.parada = false; muda.rodar(10); muda.mostrar("que parou")
    confere("rede parada: para de mandar", parou == 0)
    confere("sem resposta por 8 s, tenta de novo", voltou > 0)
    confere("e a imagem volta", muda.enviados > 500)
}

/// Se um teste foi pedido na linha de comando, roda e sai. Senao, a copia de teste abre como o app.
func rodarTestes() {
    // CommandRemote trava <pasta>: um arquivo que nunca abre nao pode parar quem chama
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
        confere("conta sem diferenciar maiusculas", mesmaConta(" Ana.Silva ", "ana.silva") && !mesmaConta("ana.silv", "ana.silva") && !mesmaConta("", "ana.silva"))
        confere("registro em uma linha", umaLinha("a\nb\r\u{2028}c\u{1b}é") == "a b  c é")
        let reg = FileManager.default.temporaryDirectory.appendingPathComponent("command-remote-teste-registro-\(getpid())")
        let cheio = (1...1000).map { "linha \($0)\n" }.joined()
        try! cheio.write(to: reg, atomically: true, encoding: .utf8)
        Servico.apararRegistro(reg, maximo: 100_000, fica: 100); confere("registro pequeno nao muda", (try? String(contentsOf: reg, encoding: .utf8)) == cheio)
        let aberto = open(reg.path, O_WRONLY | O_APPEND) // como o launchd deixa
        Servico.apararRegistro(reg, maximo: 5000, fica: 100); write(aberto, "depois\n", 7); close(aberto)
        let ficou = ((try? String(contentsOf: reg, encoding: .utf8)) ?? "").split(separator: "\n")
        confere("registro grande guarda so o fim, em linhas inteiras", ficou.count < 12 && ficou.first?.hasPrefix("linha 99") == true && ficou.suffix(2) == ["linha 1000", "depois"])
        try? FileManager.default.removeItem(at: reg)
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
        for t in ["Conexão", "Ajustes", "Sobre", "Permissões", "Janela", "Ocultar o ícone do Dock", "O app fica só na barra de menus.", "Já ligou a chave da tela? O macOS só confirma depois de reabrir o app.", "Sem ninguém por perto", "Idioma", "Segue o idioma do Mac.", "Trocar", "Mostrar o registro no Finder", "O que o app anotou, para descobrir problemas.", "Permitir conexões", "Acesso remoto desligado", "O acesso remoto foi desligado neste Mac.", "Desligar o acesso remoto?", "Há alguém conectado. A sessão será encerrada, e só dá para ligar de novo neste Mac.", "Desligar", "Fechar", "Versão", "Falta liberar permissões", "Pronto para conectar", "Sair e perder o acesso a este Mac?", "A conexão cai na hora, e ninguém entra de longe até alguém abrir o app na frente deste Mac. Para só encerrar a sessão, feche a janela no Windows.", "Sair mesmo assim"] { confere("traducao de \(t)", Idioma.textos[t] != nil) }
        testarRitmo(confere)
        testarLimite(confere)
        testarSaida(confere)
        testarLimpeza(confere)
        testarLugar(confere)
        print("unidades testadas, erros: \(ruins)")
        exit(ruins == 0 ? 0 : 1)
    }
    // CommandRemote letras: digita tudo num campo de texto proprio, sem tocar no teclado do sistema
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
}
#endif
