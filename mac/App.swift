// O app da barra de menus: junta o servidor, o menu e as janelas.
import AppKit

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
            a.messageText = Idioma.menu("Sair e perder o acesso a este Mac?")
            a.informativeText = Idioma.menu("A conexão cai na hora, e ninguém entra de longe até alguém abrir o app na frente deste Mac. Para só encerrar a sessão, feche a janela no Windows.")
            a.addButton(withTitle: Idioma.menu("Cancelar"))
            a.addButton(withTitle: Idioma.menu("Sair mesmo assim")).hasDestructiveAction = true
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
