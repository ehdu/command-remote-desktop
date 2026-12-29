// Quem e este Mac: um certificado proprio, criado uma vez. O Windows guarda a impressao dele e so manda a senha a quem a tiver.
import CryptoKit
import Foundation
import Security

// Monta a identidade so na memoria, sem espalhar a chave pelo chaveiro.
@_silgen_name("SecIdentityCreate") private func juntarIdentidade(_ a: CFAllocator?, _ c: SecCertificate, _ k: SecKey) -> Unmanaged<SecIdentity>?

enum Identidade {
    private struct Guardada: Codable { let certificado, chave: Data }
    private static let onde: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.command-remote-desktop", kSecAttrAccount as String: "identidade"]

    /// O que a pessoa compara na primeira conexao: 80 bits da impressao do certificado. Mostrado no menu e nas boas-vindas.
    private(set) static var codigo: String?

    /// nil = o chaveiro ainda nao abriu ou recusou; tente de novo depois. Nunca cria outra por causa de um erro: isso faria o Windows desconfiar do Mac.
    static func abrir() -> sec_identity_t? {
        var saida: CFTypeRef?, g: Guardada?
        #if TESTE
        g = criar(); if let g { log("codigo \(codigo(de: g.certificado))") }
        #else
        let r = SecItemCopyMatching(onde.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &saida)
        if r == errSecSuccess { g = (saida as? Data).flatMap { try? JSONDecoder().decode(Guardada.self, from: $0) } }
        else if r == errSecItemNotFound, let nova = criar(), let d = try? JSONEncoder().encode(nova) {
            let a = SecItemAdd(onde.merging([kSecValueData as String: d, kSecAttrLabel as String: "Command Remote Desktop"]) { $1 } as CFDictionary, nil)
            if a == errSecSuccess { g = nova; log("identidade criada") } else { log("identidade: chaveiro \(a)") }
        } else { log("identidade: chaveiro \(r)") }
        #endif
        guard let g, let c = SecCertificateCreateWithData(nil, g.certificado as CFData),
              let k = SecKeyCreateWithData(g.chave as CFData, [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil),
              let i = juntarIdentidade(nil, c, k)?.takeRetainedValue() else { log("identidade: indisponivel"); return nil }
        codigo = codigo(de: g.certificado)
        return sec_identity_create(i)
    }

    static func codigo(de certificado: Data) -> String {
        let letras = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ"), h = Array(SHA256.hash(data: certificado))
        var s = ""
        for i in 0..<16 {
            let bit = i * 5, v = (Int(h[bit / 8]) << 8 | Int(h[bit / 8 + 1])) >> (11 - bit % 8) & 31
            if i > 0, i % 4 == 0 { s += "-" }
            s.append(letras[v])
        }
        return s
    }

    private static func criar() -> Guardada? {
        let p = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard (try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: p) }
        let k = p.appendingPathComponent("k.pem"), c = p.appendingPathComponent("c.der"), f = p.appendingPathComponent("c.cnf")
        try? Data("[req]\ndistinguished_name=dn\nprompt=no\n[dn]\nCN=Command Remote Desktop\n".utf8).write(to: f)
        guard rodar("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", k.path),
              rodar("req", "-x509", "-new", "-sha256", "-days", "36500", "-key", k.path, "-config", f.path, "-outform", "DER", "-out", c.path),
              let pem = try? String(contentsOf: k, encoding: .utf8), let chave = try? P256.Signing.PrivateKey(pemRepresentation: pem), let cert = try? Data(contentsOf: c) else { return nil }
        return Guardada(certificado: cert, chave: chave.x963Representation)
    }

    private static func rodar(_ partes: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl"); p.arguments = partes
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
