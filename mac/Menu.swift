// O menu da barra de menus: como o app esta, a chave que liga e desliga o acesso, os ajustes e a versao.
import AppKit

let VERSAO_DO_APP = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

enum Estado { case iniciando, chaves, semRede, pronto, conectado, desligado }

/// O icone no Dock: sempre com a janela aberta, para ela nao se perder; com ela fechada, so se a pessoa quiser.
enum Dock {
    private static let chave = "iconeFixoNoDock"
    static var ocultar: Bool { get { !UserDefaults.standard.bool(forKey: chave) } set { UserDefaults.standard.set(!newValue, forKey: chave) } }
    static func politica(janela: Bool, ocultar: Bool) -> NSApplication.ActivationPolicy { janela || !ocultar ? .regular : .accessory }
    private static var abertas = Set<String>()
    static func abriu(_ j: String) { abertas.insert(j); aplicar() }
    static func fechou(_ j: String) { abertas.remove(j); aplicar() }
    static func aplicar() { NSApp.setActivationPolicy(politica(janela: !abertas.isEmpty, ocultar: ocultar)) }
}

/// O alto do menu: nome, situacao e a chave do acesso remoto.
final class Cabecalho: NSView {
    let situacao = NSTextField(labelWithString: ""), chave = NSSwitch()
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 290, height: 46))
        autoresizingMask = .width
        let nome = NSTextField(labelWithString: "Command Remote Desktop")
        nome.font = .systemFont(ofSize: 13, weight: .semibold)
        situacao.font = .systemFont(ofSize: 11); situacao.lineBreakMode = .byTruncatingTail
        chave.setAccessibilityLabel(Idioma.menu("Permitir conexões"))
        let textos = NSStackView(views: [nome, situacao])
        textos.orientation = .vertical; textos.alignment = .leading; textos.spacing = 1
        for v in [textos, chave] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            textos.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), textos.centerYAnchor.constraint(equalTo: centerYAnchor),
            chave.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), chave.centerYAnchor.constraint(equalTo: centerYAnchor),
            textos.trailingAnchor.constraint(lessThanOrEqualTo: chave.leadingAnchor, constant: -12)])
    }
    required init?(coder: NSCoder) { nil }
}

final class MenuDoMac: NSObject, NSMenuDelegate {
    let menu = NSMenu(), alto = Cabecalho()
    var aoConfigurar: () -> Void = {}, aoSair: () -> Void = {}, aoLigar: (Bool) -> Void = { _ in }
    var estado = Estado.iniciando { didSet { atualizar() } }
    var ligado = true { didSet { atualizar() } }
    /// Trocavel nos testes.
    var permitido: () -> Bool = { CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() }

    override init() {
        super.init()
        menu.delegate = self
        let i = NSMenuItem(); i.view = alto; menu.addItem(i)
        alto.chave.target = self; alto.chave.action = #selector(mudarChave)
        menu.addItem(.separator())
        menu.addItem(withTitle: Idioma.menu("Configurar"), action: #selector(configurar), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: Idioma.menu("Versão") + " " + VERSAO_DO_APP, action: nil, keyEquivalent: "")
        menu.addItem(withTitle: Idioma.menu("Sair"), action: #selector(sair), keyEquivalent: "").target = self
        atualizar()
    }

    func menuNeedsUpdate(_ m: NSMenu) { atualizar() } // as permissoes podem ter mudado desde a ultima vez

    func atualizar() {
        let (texto, atencao): (String, Bool) = switch estado {
        case .iniciando: ("Iniciando...", false)
        case .chaves: ("Esperando o Mac liberar as chaves...", true)
        case .conectado: ("Conectado", false)
        case .semRede: ("Sem rede", true)
        case .desligado: ("Acesso remoto desligado", false)
        case .pronto: permitido() ? ("Pronto para conectar", false) : ("Falta liberar permissões", true)
        }
        alto.situacao.stringValue = Idioma.menu(texto)
        alto.situacao.textColor = atencao ? .systemOrange : .secondaryLabelColor
        alto.chave.state = ligado ? .on : .off
    }

    @objc private func mudarChave() { aoLigar(alto.chave.state == .on) }
    @objc private func configurar() { aoConfigurar() }
    @objc private func sair() { aoSair() }
}
