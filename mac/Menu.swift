// O menu da barra de menus: como o app esta, o que usar no Windows e a versao.
import AppKit

let VERSAO_DO_APP = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

enum Estado { case iniciando, chaves, semRede, pronto, conectado }

/// O icone no Dock: sempre com a janela aberta, para ela nao se perder; com ela fechada, so se a pessoa quiser.
enum Dock {
    private static let chave = "iconeFixoNoDock"
    static var ocultar: Bool { get { !UserDefaults.standard.bool(forKey: chave) } set { UserDefaults.standard.set(!newValue, forKey: chave) } }
    static func politica(janela: Bool, ocultar: Bool) -> NSApplication.ActivationPolicy { janela || !ocultar ? .regular : .accessory }
    static func aplicar(janela: Bool) { NSApp.setActivationPolicy(politica(janela: janela, ocultar: ocultar)) }
}

final class MenuDoMac: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    var aoConfigurar: () -> Void = {}, aoVerDados: () -> Void = {}, aoSair: () -> Void = {}, aoMudarDock: () -> Void = {}
    var estado = Estado.iniciando { didSet { atualizar() } }
    /// Trocaveis nos testes.
    var lerEndereco: () -> String? = { ipTailscale() ?? ipLocal() }
    var permitido: () -> Bool = { CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() }

    private var ip: String?, faltaPermissao = false
    private let situacao = NSMenuItem(title: "", action: #selector(verSituacao), keyEquivalent: "")
    private let endereco = NSMenuItem(title: "", action: #selector(copiarEndereco), keyEquivalent: "")
    private let dock = NSMenuItem(title: Idioma.menu("Ocultar o ícone do Dock ao fechar a janela"), action: #selector(mudarDock), keyEquivalent: "")
    private let codigo = NSMenuItem(title: "", action: #selector(verDados), keyEquivalent: "")

    override init() {
        super.init()
        menu.delegate = self
        por(situacao, nil); menu.addItem(.separator())
        por(endereco, "doc.on.doc"); por(codigo, "checkmark.shield"); menu.addItem(.separator())
        por(NSMenuItem(title: Idioma.menu("Configurar este Mac..."), action: #selector(configurar), keyEquivalent: ""), "gearshape")
        por(dock, "dock.rectangle"); menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: Idioma.menu("Versão") + " " + VERSAO_DO_APP, action: nil, keyEquivalent: ""))
        por(NSMenuItem(title: Idioma.menu("Sair do Command Remote Desktop"), action: #selector(sair), keyEquivalent: ""), "power")
        atualizar()
    }
    private func por(_ i: NSMenuItem, _ simbolo: String?) {
        i.target = self
        if let simbolo { i.image = NSImage(systemSymbolName: simbolo, accessibilityDescription: nil) }
        menu.addItem(i)
    }

    func menuNeedsUpdate(_ m: NSMenu) { atualizar() } // rede e permissoes podem ter mudado desde a ultima vez

    func atualizar() {
        ip = lerEndereco(); faltaPermissao = !permitido()
        let (texto, cor): (String, NSColor) = switch estado {
        case .iniciando: ("Iniciando...", .systemGray)
        case .chaves: ("Esperando o Mac liberar as chaves...", .systemOrange)
        case .conectado: ("Conectado", .systemBlue)
        case .semRede: ("Sem rede", .systemOrange)
        case .pronto: faltaPermissao ? ("Falta liberar permissões", .systemOrange) : ("Pronto para conectar", .systemGreen)
        }
        dock.state = Dock.ocultar ? .on : .off
        situacao.title = Idioma.menu(texto)
        situacao.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(paletteColors: [cor]))
        endereco.title = Idioma.menu("Copiar endereço:") + " " + (ip ?? ""); endereco.isHidden = ip == nil
        codigo.title = Idioma.menu("Código deste Mac:") + " " + (Identidade.codigo ?? ""); codigo.isHidden = Identidade.codigo == nil
    }

    @objc private func verSituacao() { faltaPermissao ? aoConfigurar() : aoVerDados() }
    @objc private func copiarEndereco() {
        guard let ip else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ip, forType: .string)
    }
    @objc private func mudarDock() { Dock.ocultar.toggle(); aoMudarDock() }
    @objc private func verDados() { aoVerDados() }
    @objc private func configurar() { aoConfigurar() }
    @objc private func sair() { aoSair() }
}
