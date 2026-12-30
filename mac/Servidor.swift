// Quem atende o Windows: conexao, login, sessao, tela e area de transferencia.
import AppKit
import Carbon
import IOKit.pwr_mgt
import Network
import OpenDirectory
import ScreenCaptureKit

final class Servidor {
    private let fila = DispatchQueue(label: "command-remote", qos: .userInteractive)
    private lazy var video = Video(fila: fila)
    private let entrada = Entrada()
    // Copia grande que ficou no Windows: so vem quando colarem. O "Colar" de um menu fica segurado ate ela chegar.
    private var espera = -1 // changeCount do lugar guardado na area de transferencia
    private var colarPreso: CGPoint?
    private var menuDoBotaoDireito: CGPoint? // onde abriram o menu; vazio = menu la de cima
    private var menuPreso: CGPoint?
    private var embaixo: MenuColar.Lugar?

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
                func ver(_ vez: Int) { // o menu some aos poucos
                    fila.asyncAfter(deadline: .now() + (vez == 0 ? 0.35 : 0.1)) { [self] in
                        guard c === cliente, colarPreso != nil else { return }
                        embaixo = onde.flatMap { MenuColar.lugar($0) }
                        if embaixo?.ehMenu == true && vez < 5 { ver(vez + 1) } else { enviar(Msg.colarMenu, Data()) }
                    }
                }
                ver(0)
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
        let agora = MenuColar.lugar(r)
        guard let antes = embaixo, let agora, MenuColar.mesmo(antes, agora) else { desistirDoMenu("o lugar mudou: \(embaixo?.papel ?? "nada") -> \(agora?.papel ?? "nada"), mesma janela: \(embaixo?.janela == agora?.janela)"); return }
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
    private lazy var arquivos = Transferencias { [unowned self] t, d in fila.async { self.enviarArquivo(t, d) } }
    private var escuta: NWListener?
    private var ipAtual: String?, identidade: sec_identity_t?
    private var cliente: NWConnection?
    private let ritmo = Ritmo()
    private var telaVirtual: TelaVirtual?, saidaTela = 0
    private var fundo: Data?
    private var telaPronta = false, mudouEm = 0.0, avisoTela = 0, retomadas = 0, retomando = false, monitores: [CGDirectDisplayID] = []
    private var querCopiar = true, querBloquear = false, querApagar = false, apagado = false, saiuDeProposito = false
    private var tolerancia = ESPERA_QUEDA // segundos para voltar depois de uma queda; 0 = bloqueia ja
    private var silencio = 0 // segundos sem ouvir o Windows, que da sinal a cada segundo
    private var pausado = false // a janela no Windows esta minimizada: som e conexao seguem, imagem nao
    // Imagem espera aqui, e nao dentro da conexao: assim som, cursor e respostas passam na frente dela.
    private var saida = FilaDeSaida(), saindo = false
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
                return ritmo.podeEnviar(esperandoSair: saida.temImagem)
            }
            video.aoComprimir = { [unowned self] chave, dados in
                ritmo.saiu(dados.count)
                enviarImagem(Msg.quadro, Data([chave ? 1 : 0]) + dados)
            }
            video.aoDesistir = { [unowned self] in ritmo.desistiu() }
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
                ritmo.esvaziar()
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
                    if ok { Pendencia.limpar() } else { insistir(saidaTela) {} }
                    travando = false
                    abrirPorta()
                }
            }
            abrirPorta()
            aCada(5) { [unowned self] in abrirPorta() }
            aCada(0.25) { [unowned self] in ajustarQualidade() }
            aCada(5) { [unowned self] in if cliente != nil, let r = video.resumo() { log("5s: \(r) \(ritmo.resumo())") } }
            aCada(1.0 / 30) { [unowned self] in verCursor() }
            aCada(0.4) { [unowned self] in verTextoCopiado() }
            aCada(1) { [unowned self] in manterApagado(); conferirMesa(); ouvirSilencio() }
            aCada(600) { [unowned self] in arquivos.limpar() }
            #if !TESTE
            aCada(600) { Servico.apararRegistro() }
            #endif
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
        silencio = 0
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
            if !pausado { ritmo.retomar(); video.quadroChave() }
        case Msg.sair: saiuDeProposito = true; c.cancel(); encerrar(c)
        case Msg.ping: enviar(Msg.pong, d)
        case Msg.arqInicio...Msg.arqCancelar:
            if tipo == Msg.arqCancelar { colarPreso = nil }
            arquivos.tratar(tipo, d)
        case Msg.copiaEspera: marcarEspera()
        case Msg.recebido:
            ritmo.confirmado()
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
        // So vira a lingua dos avisos depois de entrar: um estranho nao muda a de quem esta conectado.
        let lingua = Idioma.escolher(j?["idioma"] ?? "en")
        func aviso(_ t: String) -> String { Idioma.traduzir(t, lingua) }
        guard falhas[origem, default: []].count < 5, jaEntraram.contains(origem) || falhas.values.reduce(0, { $0 + $1.count }) < 40 else { recusar(c, aviso("Muitas tentativas. Espere 5 minutos.")); return }
        guard let j, let usuario = j["usuario"], let senha = j["senha"] else { c.cancel(); return }
        let protocolo = Protocolo.de(j)
        guard protocolo >= Protocolo.minimo else { recusar(c, aviso("O app deste computador é antigo demais para este Mac. Atualize-o.")); return }
        guard !usuario.trimmingCharacters(in: .whitespaces).contains(" ") else { recusar(c, aviso("Use o nome curto da conta, sem espaços: é o nome da sua pasta de início no Mac.")); return }
        // Ainda e um estranho: so letras, numeros e pontos, para ele nao escrever o que quiser no registro.
        log("windows: versao \((j["versao"] ?? "antiga").filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }.prefix(20)) protocolo \(protocolo)")
        falhas[origem, default: []].append(Date()) // conta ja como falha, para tentativas simultaneas nao furarem o limite
        DispatchQueue.global().async {
            #if TESTE
            var ok = true
            #else
            var ok = false
            #endif
            if mesmaConta(usuario), !senha.isEmpty,
               let no = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication)),
               let reg = try? no.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil) {
                ok = (try? reg.verifyPassword(senha)) != nil
            }
            self.fila.async {
                guard ok else { log("login recusado de \(c.endpoint)"); self.recusar(c, aviso("Usuário ou senha incorretos.")); return }
                self.falhas[origem] = nil; self.jaEntraram.insert(origem)
                self.video.comSom = j["som"] != "0"
                self.aceitar(c, Int(j["maxMbps"] ?? "") ?? 80, j["tela"] ?? "", lingua: lingua, bloquear: j["bloquear"] == "1", tolerancia: j["tolerancia"].flatMap { Double($0) }.map { min(max($0, 0), 300) } ?? ESPERA_QUEDA)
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

    private func aceitar(_ c: NWConnection, _ maxMbps: Int, _ tela: String, lingua: String, bloquear: Bool, tolerancia: Double) {
        guard c.state == .ready else { return }
        guard permitindo else { recusar(c, Idioma.traduzir("O acesso remoto foi desligado neste Mac.", lingua)); return }
        #if !TESTE
        guard CGPreflightScreenCaptureAccess() else { recusar(c, Idioma.traduzir("Libere a Gravação de Tela para o Command Remote Desktop, nos Ajustes do Mac.", lingua)); return }
        #endif
        if let antigo = cliente { encerrar(antigo, trocando: true); recusar(antigo, Idioma.aviso("Outro computador se conectou a este Mac.")) }
        cliente = c; Idioma.cliente = lingua
        // Antes de tudo: se o app cair ja no comeco, quem abrir depois sabe que tem de bloquear.
        querBloquear = bloquear; self.tolerancia = tolerancia; silencio = 0
        if bloquear { Pendencia.marcar() } else { Pendencia.limpar() }
        video.escondendo = false; video.segurando = false; video.telaCerta = nil
        saiuDeProposito = false
        colarPreso = nil
        ultimoCursor = Data()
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
        video.mudarLimite(maxMbps, comecar: true)
        pausado = false; saida = FilaDeSaida(); saindo = false
        ritmo.recomecar()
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

    /// O Wi-Fi caiu ou o PC dormiu: o macOS levaria uns 15 segundos para perceber sozinho.
    private func ouvirSilencio() {
        guard let c = cliente else { return }
        silencio += 1
        if silencio == 8 { log("o Windows parou de responder"); c.cancel(); encerrar(c) }
    }

    /// `trocando`: outra conexao, talvez a mesma pessoa voltando, assume agora. Bloquear aqui fecharia a tela na cara dela.
    private func encerrar(_ c: NWConnection, trocando: Bool = false) {
        guard c === cliente else { return }
        cliente = nil
        if let u = video.paraFundo { DispatchQueue.global(qos: .utility).async { if let d = Fundo.desfocar(CIImage(cvPixelBuffer: u)) { self.fila.async { self.fundo = d } } } }
        video.parar()
        arquivos.parar()
        entrada.soltarTudo()
        IOPMAssertionRelease(energia)
        if let a = atividade { ProcessInfo.processInfo.endActivity(a); atividade = nil }
        log("desconectado")
        // Fechou a janela: bloqueia ja. Queda: espera o que a pessoa escolheu, para quem reconectar achar tudo como estava.
        saidaTela += 1
        let s = saidaTela
        let jaGuardou = saiuDeProposito || tolerancia == 0 && !trocando
        func depois(_ espera: Double, _ f: @escaping (Servidor) -> Void) {
            fila.asyncAfter(deadline: .now() + espera) { [weak self] in if let self, s == self.saidaTela, self.cliente == nil { f(self) } }
        }
        // Quem bloqueou ao fechar nao bloqueia de novo: derrubaria quem entrou depois, por outro programa ou sentado no Mac.
        if jaGuardou { guardarMac(s) { depois(ESPERA_QUEDA) { $0.telaVirtual = nil } } }
        else { depois(trocando ? ESPERA_QUEDA : tolerancia) { eu in eu.guardarMac(s) { eu.telaVirtual = nil } } }
        mostrarPronto()
    }

    /// Bloqueia primeiro e so depois devolve a imagem ao monitor, para nada aparecer nele no meio.
    private func guardarMac(_ s: Int, _ depois: @escaping () -> Void) {
        guard querBloquear else { devolverMonitor(); depois(); return }
        Privacidade.bloquear(fila) { [weak self] ok in
            log("mac bloqueado ao desconectar: \(ok ? "sim" : "nao")")
            guard let self, s == self.saidaTela, self.cliente == nil else { return }
            guard ok else { self.insistir(s, depois); return }
            Pendencia.limpar()
            self.devolverMonitor()
            depois()
        }
    }

    /// Nao bloqueou: o monitor continua como esta (apagado, se a sessao pediu) e tenta de novo ate dar certo ou alguem conectar.
    private func insistir(_ s: Int, _ depois: @escaping () -> Void) {
        fila.asyncAfter(deadline: .now() + INSISTIR) { [weak self] in
            guard let self, s == self.saidaTela, self.cliente == nil else { return }
            Privacidade.bloquear(self.fila) { [weak self] ok in
                guard let self, s == self.saidaTela, self.cliente == nil else { return }
                guard ok else { self.insistir(s, depois); return } // sem escrever a cada vez: pode durar dias
                log("mac bloqueado depois de insistir: sim")
                Pendencia.limpar()
                self.devolverMonitor()
                depois()
            }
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
        saida.imagem(pacote(tipo, d))
        escoar()
    }
    /// So o conteudo espera a vez, com o fim e o erro que vem depois dele: o Windows conta com essa ordem. Aviso de copia e confirmacao vao direto.
    private func enviarArquivo(_ tipo: UInt8, _ d: Data) {
        guard [Msg.arqDadosMac, Msg.arqFimMac, Msg.arqErro].contains(tipo) else { enviar(tipo, d); return }
        guard cliente != nil else { return }
        saida.arquivo(pacote(tipo, d))
        escoar()
    }
    private func escoar() {
        guard !saindo, let c = cliente, let p = saida.tirar() else { return }
        saindo = true
        c.send(content: p, completion: .contentProcessed { [weak self, weak c] e in
            guard let self, let c else { return }
            if e != nil { c.cancel(); return }
            guard c === self.cliente else { return }
            self.saindo = false
            self.escoar()
        })
    }

    /// Alguem conectado agora? Quem chama e o menu, na linha principal.

    private func ajustarQualidade() {
        guard cliente != nil, let novo = ritmo.ajustar(bitrate: video.bitrate, limite: video.limite) else { return }
        video.mudarBitrate(novo)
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
