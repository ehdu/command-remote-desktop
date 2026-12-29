// Testes que rodam dentro da copia de teste. Chamados por testar.sh; nada disto vai para o app de verdade.
#if TESTE
import AppKit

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
