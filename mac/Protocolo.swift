// O que os dois lados combinam: porta, mensagens e versao. E os enderecos deste Mac.
// Mensagens: [tipo: 1 byte][tamanho: 4 bytes, big-endian][conteudo]
import Foundation
import Network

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
let INSISTIR = 0.5
#else
let ESPERA_QUEDA = 60.0 // tempo para reconectar depois de uma queda, antes de bloquear e devolver a tela
let INSISTIR = 5.0 // entre uma tentativa de bloquear que falhou e a seguinte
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

/// Uma linha por aviso: parte do texto pode vir de quem esta do outro lado, e uma quebra ali criaria uma linha falsa.
func log(_ t: String) { FileHandle.standardError.write(Data("\(Date()) \(umaLinha(t))\n".utf8)) }
func umaLinha(_ t: String) -> String { String(String.UnicodeScalarView(t.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : $0 })) }

/// O nome da conta, como a pessoa digitou no Windows: maiusculas nao importam.
func mesmaConta(_ digitado: String, _ conta: String = NSUserName()) -> Bool { digitado.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(conta) == .orderedSame }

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
