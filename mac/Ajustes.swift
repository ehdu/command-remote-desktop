// A janela de ajustes, para depois de instalado. O primeiro uso continua nas boas-vindas (BoasVindas.swift).
import SwiftUI

private func t(_ pt: String) -> String { Idioma.menu(pt) }

/// Nome a direita, conteudo a esquerda, como nos ajustes dos apps do macOS.
private struct Campo<C: View>: View {
    let nome: String
    @ViewBuilder let conteudo: () -> C
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(t(nome) + ":").fontWeight(.medium).multilineTextAlignment(.trailing).frame(width: 150, alignment: .trailing)
            VStack(alignment: .leading, spacing: 12, content: conteudo).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Uma linha com o que ja esta certo, ou com o botao que resolve.
private struct Item: View {
    let nome: String, frase: String, certo: Bool, feito: String, botao: String
    var obrigatorio = false
    let acao: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(certo ? Color.green : obrigatorio ? .red : .gray).frame(width: 9, height: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) { Text(t(nome)); if !frase.isEmpty { Explicacao(frase) } }
            Spacer(minLength: 12)
            if certo { Text(t(feito)).foregroundStyle(.secondary) } else { Button(t(botao), action: acao) }
        }
    }
}

private struct Explicacao: View {
    let texto: String
    init(_ s: String) { texto = s }
    var body: some View { Text(t(texto)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private extension View {
    func pagina() -> some View { font(.system(size: 13)).padding(.horizontal, 32).padding(.vertical, 28).frame(width: 640) }
}

struct AbaConexao: View {
    @ObservedObject var s: Situacao
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(t("No Windows, abra o Command Remote Desktop Connection e use:")).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Campo(nome: "Computador") {
                HStack(alignment: .firstTextBaseline) {
                    Text(s.endereco ?? t("Sem rede")).font(.system(size: 15, weight: .semibold)).monospacedDigit().textSelection(.enabled)
                    Spacer()
                    if let ip = s.endereco { Button(t(s.copiado == ip ? "Copiado" : "Copiar")) { s.copiar(ip) } }
                }
            }
            Campo(nome: "Usuário") { VStack(alignment: .leading, spacing: 3) { Text(NSUserName()).fontWeight(.semibold).textSelection(.enabled); Explicacao("e a senha deste Mac") } }
            Campo(nome: "Código") {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) { Text(s.codigo ?? "...").font(.system(size: 13, weight: .semibold, design: .monospaced)).textSelection(.enabled); Explicacao("compare na primeira conexão") }
                    Spacer()
                    if let c = s.codigo { Button(t(s.copiado == c ? "Copiado" : "Copiar")) { s.copiar(c) } }
                }
            }
        }.pagina()
    }
}

struct AbaAjustes: View {
    @ObservedObject var s: Situacao
    var reabrir: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Campo(nome: "Permissões") {
                Item(nome: "Gravação de Tela e do Áudio", frase: "Mostra a tela e toca o som no seu computador.", certo: s.tela, feito: "Liberado", botao: "Liberar", obrigatorio: true, acao: s.liberarTela)
                if !s.tela && s.pediuTela {
                    HStack(alignment: .firstTextBaseline) { Explicacao("Já ligou a chave da tela? O macOS só confirma depois de reabrir o app."); Spacer(); Button(t("Reabrir"), action: reabrir) }.padding(.leading, 17)
                }
                Item(nome: "Acessibilidade", frase: "Permite usar o mouse e o teclado à distância.", certo: s.acesso, feito: "Liberado", botao: "Liberar", obrigatorio: true, acao: s.liberarAcesso)
            }
            Campo(nome: "Janela") {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(t("Ocultar o ícone do Dock"), isOn: $s.ocultarDock).toggleStyle(.checkbox)
                    Explicacao("O ícone some quando a janela fecha. O app continua na barra de menus.").padding(.leading, 20)
                }
            }
            Campo(nome: "Sem ninguém por perto") {
                Item(nome: "Tailscale", frase: "Só é preciso para usar o Mac de fora de casa.", certo: s.ip != nil, feito: "Conectado", botao: "Abrir", acao: s.abrirTailscale)
                Item(nome: "Não dormir e religar após queda de energia", frase: s.energia ? "" : "O Mac pede a sua senha uma vez.", certo: s.energia, feito: "Ligado", botao: "Ligar", acao: s.ligarEnergia)
                Item(nome: "Entrar na conta ao ligar", frase: s.login ? "" : s.cofre ? "Primeiro desligue o FileVault. O disco fica menos protegido." : "Escolha a sua conta em \"Iniciar sessão automaticamente\".", certo: s.login, feito: "Ligado", botao: "Abrir Ajustes", acao: s.abrirLogin)
            }
            Campo(nome: "Idioma") {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) { Text(["pt": "Português", "es": "Español"][Idioma.sistema] ?? "English"); Explicacao("Segue o idioma do Mac.") }
                    Spacer()
                    Button(t("Trocar")) { Situacao.ajustes("com.apple.Localization-Settings.extension") }
                }
            }
        }.pagina()
    }
}

struct AbaSobre: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            Text("Command Remote Desktop").font(.system(size: 20, weight: .bold))
            Text(t("Versão") + " " + VERSAO_DO_APP).foregroundStyle(.secondary).textSelection(.enabled)
            Button(t("Mostrar o registro no Finder")) { NSWorkspace.shared.activateFileViewerSelecting([Servico.registroInstalado]) }.padding(.top, 10)
            Explicacao("O que o app anotou, para descobrir problemas.")
        }.pagina()
    }
}

final class JanelaAjustes: NSObject, NSWindowDelegate {
    enum Aba: Int, CaseIterable { case conexao, ajustes, sobre }
    private var janela: NSWindow?, situacao: Situacao?, abas: NSTabViewController?

    func abrir(_ a: Aba) {
        if janela == nil {
            let s = Situacao(.sozinho) // nesta etapa ela tambem relê energia e login
            let (j, c) = Self.montar(s)
            j.delegate = self; j.center()
            (janela, situacao, abas) = (j, s, c)
            s.acompanhar()
            Dock.abriu("ajustes")
        }
        abas?.selectedTabViewItemIndex = a.rawValue
        NSApp.activate(ignoringOtherApps: true)
        janela?.makeKeyAndOrderFront(nil)
    }

    static func montar(_ s: Situacao) -> (NSWindow, NSTabViewController) {
        let c = NSTabViewController()
        c.tabStyle = .toolbar; c.canPropagateSelectedChildViewControllerTitle = false
        func por<V: View>(_ v: V, _ nome: String, _ simbolo: String) {
            let h = NSHostingController(rootView: v); h.sizingOptions = .preferredContentSize
            let i = NSTabViewItem(viewController: h); i.label = t(nome); i.image = NSImage(systemSymbolName: simbolo, accessibilityDescription: nil)
            c.addTabViewItem(i)
        }
        por(AbaConexao(s: s), "Conexão", "display")
        por(AbaAjustes(s: s, reabrir: { exit(1) /* o servico reabre */ }), "Ajustes", "slider.horizontal.3")
        por(AbaSobre(), "Sobre", "info.circle")
        let j = NSWindow(contentViewController: c)
        j.title = "Command Remote Desktop"; j.styleMask = [.titled, .closable, .miniaturizable]; j.toolbarStyle = .preference; j.isReleasedWhenClosed = false
        return (j, c)
    }

    func windowWillClose(_ n: Notification) {
        situacao?.parar()
        (janela, situacao, abas) = (nil, nil, nil)
        Dock.fechou("ajustes")
    }
}
