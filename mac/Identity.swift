// Who this Mac is: its own certificate, created once. Windows stores its fingerprint and only sends the password to whoever has it.
import CryptoKit
import Foundation
import Security

// Builds the identity only in memory, without spreading the key around the keychain.
@_silgen_name("SecIdentityCreate") private func joinIdentity(_ a: CFAllocator?, _ c: SecCertificate, _ k: SecKey) -> Unmanaged<SecIdentity>?

enum Identity {
    /// Lives in the keychain of installed Macs: the names in quotes must never change.
    struct Stored: Codable {
        let certificate, key: Data
        enum CodingKeys: String, CodingKey { case certificate = "certificado", key = "chave" }
    }
    private static let location: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.command-remote-desktop", kSecAttrAccount as String: "identidade"]

    /// What the person compares on the first connection: 80 bits of the certificate's fingerprint. Shown in the menu and in the welcome screens.
    private(set) static var code: String?

    /// nil = the keychain has not opened yet or refused; try again later. Never creates another because of an error: that would make Windows distrust the Mac.
    static func open() -> sec_identity_t? {
        var output: CFTypeRef?, g: Stored?
        #if TESTING
        g = create(); if let g { log("code \(code(of: g.certificate))") }
        #else
        let r = SecItemCopyMatching(location.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &output)
        if r == errSecSuccess { g = (output as? Data).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } }
        else if r == errSecItemNotFound, let fresh = create(), let d = try? JSONEncoder().encode(fresh) {
            let a = SecItemAdd(location.merging([kSecValueData as String: d, kSecAttrLabel as String: "Command Remote Desktop"]) { $1 } as CFDictionary, nil)
            if a == errSecSuccess { g = fresh; log("identity created") } else { log("identity: keychain \(a)") }
        } else { log("identity: keychain \(r)") }
        #endif
        guard let g, let c = SecCertificateCreateWithData(nil, g.certificate as CFData),
              let k = SecKeyCreateWithData(g.key as CFData, [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil),
              let i = joinIdentity(nil, c, k)?.takeRetainedValue() else { log("identity: unavailable"); return nil }
        code = code(of: g.certificate)
        return sec_identity_create(i)
    }

    static func code(of certificate: Data) -> String {
        let letters = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ"), h = Array(SHA256.hash(data: certificate))
        var s = ""
        for i in 0..<16 {
            let bit = i * 5, v = (Int(h[bit / 8]) << 8 | Int(h[bit / 8 + 1])) >> (11 - bit % 8) & 31
            if i > 0, i % 4 == 0 { s += "-" }
            s.append(letters[v])
        }
        return s
    }

    private static func create() -> Stored? {
        let p = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard (try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: p) }
        let k = p.appendingPathComponent("k.pem"), c = p.appendingPathComponent("c.der"), f = p.appendingPathComponent("c.cnf")
        try? Data("[req]\ndistinguished_name=dn\nprompt=no\n[dn]\nCN=Command Remote Desktop\n".utf8).write(to: f)
        guard run("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", k.path),
              run("req", "-x509", "-new", "-sha256", "-days", "36500", "-key", k.path, "-config", f.path, "-outform", "DER", "-out", c.path),
              let pem = try? String(contentsOf: k, encoding: .utf8), let key = try? P256.Signing.PrivateKey(pemRepresentation: pem), let cert = try? Data(contentsOf: c) else { return nil }
        return Stored(certificate: cert, key: key.x963Representation)
    }

    private static func run(_ parts: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl"); p.arguments = parts
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
