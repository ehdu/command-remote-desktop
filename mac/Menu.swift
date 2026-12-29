// O menu da barra de menus: como o app esta, a chave que liga e desliga o acesso, e os ajustes.
import AppKit

let VERSAO_DO_APP = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

enum Estado { case iniciando, chaves, semRede, pronto, conectado, desligado }

/// O icone no Dock: so se a pessoa quiser. Com ele oculto, nem a janela de ajustes o mostra: bastaria aparecer uma vez para o macOS o guardar nos apps recentes do Dock.
/// As boas-vindas sao a excecao, para nao se perderem atras dos Ajustes do macOS.
enum Dock {
    private static let chave = "iconeFixoNoDock"
    static var ocultar: Bool { get { !UserDefaults.standard.bool(forKey: chave) } set { UserDefaults.standard.set(!newValue, forKey: chave) } }
    static var boasVindas = false { didSet { aplicar() } }
    static func politica(boasVindas: Bool, ocultar: Bool) -> NSApplication.ActivationPolicy { boasVindas || !ocultar ? .regular : .accessory }
    static func aplicar() { NSApp.setActivationPolicy(politica(boasVindas: boasVindas, ocultar: ocultar)) }
}

/// A chave do macOS fica cinza em janela que nao esta ativa, e um menu nunca esta. Esta mostra a cor de destaque sempre que ligada.
final class Chave: NSControl {
    var ligada = true { didSet { if ligada != oldValue { animator().posicao = ligada ? 1 : 0 } } }
    /// 0 = desligada, 1 = ligada; no meio, a caminho.
    @objc dynamic var posicao: CGFloat = 1 { didSet { needsDisplay = true } }
    override static func defaultAnimation(forKey k: NSAnimatablePropertyKey) -> Any? {
        guard k == "posicao" else { return super.defaultAnimation(forKey: k) }
        let a = CABasicAnimation(); a.duration = 0.18; return a
    }
    override var intrinsicContentSize: NSSize { NSSize(width: 42, height: 24) }
    override func draw(_ r: NSRect) {
        let b = bounds, fundo = NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2)
        NSColor.tertiaryLabelColor.setFill(); fundo.fill()
        NSColor.controlAccentColor.withAlphaComponent(posicao).setFill(); fundo.fill()
        let l = b.height - 4
        NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: 2 + (b.width - l - 4) * posicao, y: 2, width: l, height: l)).fill()
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {} // sem isto o mouseUp nao vem para ca
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { performClick(nil) } }
    override func performClick(_ s: Any?) { ligada.toggle(); sendAction(action, to: target) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .switch }
    override func accessibilityValue() -> Any? { ligada ? 1 : 0 }
    override func accessibilityPerformPress() -> Bool { performClick(nil); return true }
}

/// O alto do menu: nome, situacao e a chave do acesso remoto.
final class Cabecalho: NSView {
    let situacao = NSTextField(labelWithString: ""), chave = Chave()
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

/// Os atalhos da janela de ajustes. Sem Command+Q de proposito: ali seria facil cortar o acesso remoto sem querer.
func atalhosDaJanela() -> NSMenu {
    let m = NSMenu(), i = NSMenuItem(), s = NSMenu()
    s.addItem(withTitle: Idioma.menu("Copiar"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    s.addItem(withTitle: Idioma.menu("Fechar"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    i.submenu = s; m.addItem(i)
    return m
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
        menu.addItem(withTitle: Idioma.menu("Configurar"), action: #selector(configurar), keyEquivalent: ",").target = self
        menu.addItem(withTitle: Idioma.menu("Sair"), action: #selector(sair), keyEquivalent: "q").target = self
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
        alto.chave.ligada = ligado
    }

    @objc private func mudarChave() { aoLigar(alto.chave.ligada) }
    @objc private func configurar() { aoConfigurar() }
    @objc private func sair() { aoSair() }
}
