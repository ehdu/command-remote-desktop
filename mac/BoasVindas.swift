// As telas de boas-vindas: levam a cada permissao e ao que faz o Mac voltar sozinho. As cores sao as do sistema, claras ou escuras.
import SwiftUI

/// O que ja esta certo neste Mac. Le tudo do sistema; a tela muda sozinha quando algo muda.
final class Situacao: ObservableObject {
    enum Etapa: Int { case inicio, permissoes, sozinho, pronto }
    /// Guardada: ao liberar a tela, o macOS fecha e reabre o app, e ele volta para o mesmo ponto.
    @Published var etapa: Etapa { didSet { UserDefaults.standard.set(etapa.rawValue, forKey: Self.chave) } }
    @Published var tela = false
    @Published var acesso = false
    @Published var energia = false
    @Published var login = false
    @Published var cofre = false
    @Published var pediuTela = false
    @Published var copiado: String?
    func copiar(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string); copiado = s }
    @Published var ocultarDock = Dock.ocultar { didSet {
        Dock.ocultar = ocultarDock; Dock.aplicar()
        let j = NSApp.keyWindow // ao sair do Dock, o macOS pode mandar a janela para tras
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true); j?.makeKeyAndOrderFront(nil) }
    } }
    @Published var ip: String?      // no Tailscale
    @Published var endereco: String? // o que usar no Windows
    @Published var codigo: String?
    static let chave = "boasVindasEtapa"
    static var emAndamento: Etapa? { (UserDefaults.standard.object(forKey: chave) as? Int).flatMap(Etapa.init) }

    private var relogio: Timer?, voltas = 0, lendo = false

    init(_ e: Etapa) { etapa = e; reler() }
    func acompanhar() {
        reler()
        relogio = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.reler() }
    }
    func parar() { relogio?.invalidate(); relogio = nil }

    func reler() {
        func por<T: Equatable>(_ c: ReferenceWritableKeyPath<Situacao, T>, _ v: T) { if self[keyPath: c] != v { self[keyPath: c] = v } }
        por(\.tela, CGPreflightScreenCaptureAccess())
        por(\.acesso, AXIsProcessTrusted())
        por(\.ip, ipTailscale()); por(\.endereco, ip ?? ipLocal()); por(\.codigo, Identidade.codigo)
        voltas += 1
        guard !lendo, voltas == 1 || (etapa == .sozinho && voltas % 3 == 0) else { return }
        lendo = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let e = Self.energiaCerta(Self.saida("/usr/bin/pmset", "-g", "custom")), c = Self.saida("/usr/bin/fdesetup", "status").contains("FileVault is On")
            let l = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.loginwindow.plist")?["autoLoginUser"] as? String == NSUserName()
            DispatchQueue.main.async { self?.lendo = false; self?.energia = e; self?.cofre = c; self?.login = l && !c }
        }
    }

    /// Na tomada: nunca dormir e, nos Macs que tem a opcao, religar quando a energia volta.
    static func energiaCerta(_ t: String) -> Bool {
        var naTomada = false, dorme = true, religa: Bool?
        for l in t.split(separator: "\n") {
            if !l.hasPrefix(" ") { naTomada = l.hasPrefix("AC Power"); continue }
            let p = l.split(separator: " ")
            guard naTomada, p.count == 2 else { continue }
            if p[0] == "sleep" { dorme = p[1] != "0" }
            if p[0] == "autorestart" { religa = p[1] == "1" }
        }
        return !dorme && religa != false
    }
    static func saida(_ exe: String, _ partes: String...) -> String {
        let p = Process(), c = Pipe()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = partes; p.standardOutput = c; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let d = c.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }

    // MARK: O que os botoes fazem

    static func ajustes(_ onde: String) { if let u = URL(string: "x-apple.systempreferences:" + onde) { NSWorkspace.shared.open(u) } }
    /// O pedido do sistema poe o app na lista; depois abre a tela onde fica a chave.
    func liberarTela() {
        CGRequestScreenCaptureAccess(); pediuTela = true
        Self.ajustes("com.apple.preference.security?Privacy_ScreenCapture")
    }
    func liberarAcesso() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        Self.ajustes("com.apple.preference.security?Privacy_Accessibility")
    }
    /// O proprio macOS pede a senha de administrador; o app nao a ve.
    func ligarEnergia() {
        let pedido = Idioma.menu("O Command Remote Desktop quer impedir o repouso do Mac e religá-lo depois de uma queda de energia.")
        NSAppleScript(source: "do shell script \"/usr/bin/pmset -c sleep 0 autorestart 1\" with prompt \"\(pedido)\" with administrator privileges")?.executeAndReturnError(nil)
        voltas = 2
    }
    func abrirLogin() { Self.ajustes(cofre ? "com.apple.settings.PrivacySecurity.extension?FileVault" : "com.apple.Users-Groups-Settings.extension") }
    func abrirTailscale() {
        let app = URL(fileURLWithPath: "/Applications/Tailscale.app")
        if FileManager.default.fileExists(atPath: app.path) { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
        else { NSWorkspace.shared.open(URL(string: "https://tailscale.com/download/mac")!) }
    }
}

struct TelaBoasVindas: View {
    @ObservedObject var s: Situacao
    var reabrir: () -> Void = {}
    var concluir: () -> Void = {}
    private func t(_ pt: String) -> String { Idioma.menu(pt) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: s.etapa == .inicio || s.etapa == .pronto ? .center : .leading, spacing: 20) { miolo }
                .padding(.horizontal, 48).padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 12) { rodape }.controlSize(.large).padding(.horizontal, 24).frame(height: 68)
        }
        .frame(width: 720, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var miolo: some View {
        switch s.etapa {
        case .inicio:
            icone(128)
            titulo("Bem-vindo ao Command Remote Desktop", "Use este Mac de qualquer lugar, pelo Windows.\nFalta liberar duas permissões e pronto.", centro: true)
        case .permissoes:
            titulo("Permissões necessárias", s.tela && s.acesso ? "Tudo certo por aqui." : "A Apple exige que você mesmo ligue. O botão leva direto à tela certa.")
            grupo {
                linha("display", "Gravação de Tela e do Áudio", "Mostra a tela e toca o som no seu computador.") {
                    if s.tela { feito("Liberado") } else { botao("Liberar", forte: true, s.liberarTela) }
                }
                Divider()
                linha("accessibility", "Acessibilidade", "Permite usar o mouse e o teclado à distância.") {
                    if s.acesso { feito("Liberado") } else { botao("Liberar", forte: s.tela, s.liberarAcesso) }
                }
            }
            if !s.tela && s.pediuTela {
                dica("Já ligou a chave da tela? O macOS só confirma depois de reabrir o app. Ele volta neste ponto.") { Button(t("Reabrir"), action: reabrir) }
            } else if !(s.tela && s.acesso) {
                dica("Nos Ajustes, ligue a chave do Command Remote Desktop e volte para cá. Se o macOS pedir para encerrar e reabrir, aceite.") { EmptyView() }
            }
        case .sozinho:
            titulo("Funcionar sem ninguém por perto", "Opcional, mas é o que faz o Mac voltar sozinho se faltar luz.")
            grupo {
                linha("network", "Tailscale", "Só é preciso para usar o Mac de fora de casa.") {
                    if s.ip != nil { feito("Conectado") } else { botao("Abrir", s.abrirTailscale) }
                }
                Divider()
                linha("bolt", "Não dormir e religar após queda de energia", "O Mac pede a sua senha uma vez.") {
                    if s.energia { feito("Ligado") } else { botao("Ligar", s.ligarEnergia) }
                }
                Divider()
                linha("key", "Entrar na conta ao ligar", s.cofre ? "Primeiro desligue o FileVault. O disco fica menos protegido." : "Escolha a sua conta em \"Iniciar sessão automaticamente\".") {
                    if s.login { feito("Ligado") } else { botao("Abrir Ajustes", s.abrirLogin) }
                }
            }
        case .pronto:
            icone(80)
            titulo("Pronto para conectar", "No Windows, abra o Command Remote Desktop Connection e use:", centro: true)
            grupo {
                dado("Computador") {
                    Text(s.endereco ?? t("Sem rede")).font(.system(size: 20, weight: .semibold)).monospacedDigit().textSelection(.enabled)
                    Spacer()
                    if let ip = s.endereco {
                        Button(t(s.copiado == ip ? "Copiado" : "Copiar")) { s.copiar(ip) }.controlSize(.large)
                    }
                }
                Divider()
                dado("Usuário") {
                    Text(NSUserName()).font(.system(size: 16, weight: .semibold)).textSelection(.enabled)
                    Spacer()
                    Text(t("e a senha deste Mac")).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Divider()
                dado("Código") {
                    Text(s.codigo ?? "...").font(.system(size: 16, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                    Spacer()
                    Text(t("compare na primeira conexão")).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var rodape: some View {
        switch s.etapa {
        case .inicio:
            Spacer(); avancar("Começar", .permissoes)
        case .permissoes:
            voltar(.inicio); Spacer(); avancar("Continuar", .sozinho).disabled(!(s.tela && s.acesso))
        case .sozinho:
            voltar(.permissoes); Spacer(); avancar("Continuar", .pronto)
        case .pronto:
            voltar(.sozinho)
            Spacer()
            Text(t("Ele fica na barra de menus, no alto da tela.")).font(.system(size: 13)).foregroundStyle(.secondary)
            Button(t("Concluir"), action: concluir).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Pecas

    private func icone(_ l: CGFloat) -> some View { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: l, height: l).accessibilityHidden(true) }
    private func titulo(_ a: String, _ b: String, centro: Bool = false) -> some View {
        VStack(alignment: centro ? .center : .leading, spacing: 8) {
            Text(t(a)).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(t(b)).font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(3).multilineTextAlignment(centro ? .center : .leading)
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func grupo<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0, content: c)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
    }
    private func linha<C: View>(_ simbolo: String, _ nome: String, _ frase: String, @ViewBuilder _ lado: () -> C) -> some View {
        HStack(spacing: 16) {
            Image(systemName: simbolo).font(.system(size: 18)).foregroundStyle(Color.accentColor).frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(t(nome)).font(.system(size: 15, weight: .semibold))
                Text(t(frase)).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            lado()
        }.padding(.horizontal, 18).padding(.vertical, 14)
    }
    private func dado<C: View>(_ nome: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 16) { Text(t(nome)).font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 96, alignment: .leading); c() }.padding(.horizontal, 18).frame(minHeight: 54)
    }
    private func feito(_ n: String) -> some View { Label(t(n), systemImage: "checkmark.circle.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green) }
    @ViewBuilder private func botao(_ n: String, forte: Bool = false, _ f: @escaping () -> Void) -> some View {
        if forte { Button(t(n), action: f).buttonStyle(.borderedProminent).controlSize(.large) } else { Button(t(n), action: f).buttonStyle(.bordered).controlSize(.large) }
    }
    private func dica<C: View>(_ n: String, @ViewBuilder _ lado: () -> C) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(t(n)).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            lado()
        }.padding(.horizontal, 16).padding(.vertical, 12).background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
    private func avancar(_ n: String, _ e: Situacao.Etapa) -> some View { Button(t(n)) { s.etapa = e }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction) }
    private func voltar(_ e: Situacao.Etapa) -> some View { Button(t("Voltar")) { s.etapa = e } }
}

final class JanelaBoasVindas: NSObject, NSWindowDelegate {
    private var janela: NSWindow?, situacao: Situacao?

    /// Abre se faltar permissao, ou se a pessoa parou no meio. Num Mac ja configurado, nao aparece.
    func abrirSePreciso() {
        if let e = Situacao.emAndamento { abrir(e) } else if !CGPreflightScreenCaptureAccess() || !AXIsProcessTrusted() { abrir(.inicio) }
    }
    func abrir(_ e: Situacao.Etapa) {
        if janela == nil {
            let s = Situacao(e)
            let v = TelaBoasVindas(s: s, reabrir: { exit(1) /* o servico reabre */ }, concluir: { [weak self] in self?.janela?.close() })
            let j = NSWindow(contentViewController: NSHostingController(rootView: v))
            j.title = "Command Remote Desktop"; j.styleMask = [.titled, .closable, .miniaturizable]; j.titlebarAppearsTransparent = true
            j.isReleasedWhenClosed = false; j.delegate = self; j.center()
            (janela, situacao) = (j, s)
            s.acompanhar()
            Dock.boasVindas = true // enquanto isso fica no Dock, para nao se perder atras dos Ajustes
        }
        NSApp.activate(ignoringOtherApps: true)
        janela?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) {
        // Com as permissoes dadas, terminou. Sem elas, volta neste ponto na proxima vez.
        if CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() { UserDefaults.standard.removeObject(forKey: Situacao.chave) }
        situacao?.parar()
        (janela, situacao) = (nil, nil)
        Dock.boasVindas = false
    }
}
