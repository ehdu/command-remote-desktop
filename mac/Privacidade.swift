// Bloqueio do Mac e monitor apagado.
import AppKit

enum Privacidade {
    #if TESTE
    private static var falhas = Int(ProcessInfo.processInfo.environment["BLOQUEIO_FALHA"] ?? "") ?? 0 // quantas vezes o bloqueio falha antes de dar certo
    #endif
    static func bloqueado() -> Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    /// O mesmo que o menu Apple > Bloquear Tela. `pronto` diz se bloqueou mesmo.
    static func bloquear(_ fila: DispatchQueue, _ pronto: @escaping (Bool) -> Void) {
        #if TESTE
        if falhas > 0 { falhas -= 1; log("bloqueio falhou de mentira"); fila.async { pronto(false) }; return }
        log("BLOQUEARIA"); fila.async { pronto(true) }
        #else
        if bloqueado() { fila.async { pronto(true) }; return }
        if let l = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW), let f = dlsym(l, "SACLockScreenImmediate") {
            typealias F = @convention(c) () -> Int32
            _ = unsafeBitCast(f, to: F.self)()
        }
        func ver(_ vez: Int) {
            if bloqueado() || vez >= 30 { pronto(bloqueado()); return }
            fila.asyncAfter(deadline: .now() + 0.1) { ver(vez + 1) }
        }
        fila.async { ver(0) }
        #endif
    }

    /// Deixa pretos os monitores de verdade. So a saida para o monitor muda: a imagem capturada continua normal.
    /// Se o app fechar ou cair, o macOS desfaz sozinho.
    static func apagar(menos virtual: CGDirectDisplayID?) -> Int {
        #if TESTE
        return 1
        #else
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0, feitos = 0
        guard CGGetOnlineDisplayList(16, &ids, &n) == .success else { return 0 }
        for id in ids.prefix(Int(n)) where id != virtual {
            if CGSetDisplayTransferByFormula(id, 0, 0, 1, 0, 0, 1, 0, 0, 1) == .success { feitos += 1 }
        }
        return feitos
        #endif
    }

    static func acender() {
        #if !TESTE
        CGDisplayRestoreColorSyncSettings()
        #endif
    }
}

/// Marca em disco: ha uma sessao remota que pediu para bloquear o Mac no fim. Se o app cair, quem abrir depois ainda sabe disso.
/// Vale so ate o Mac reiniciar, porque ai a sessao ja acabou.
enum Pendencia {
    #if TESTE
    static let onde = FileManager.default.temporaryDirectory.appendingPathComponent("command-remote-teste-bloquear")
    #else
    static let onde = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.command-remote-desktop/bloquear")
    #endif

    /// Muda a cada vez que o Mac liga.
    private static let ligacao: String = {
        var n = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &n, nil, 0) == 0, n > 1 else { return "?" }
        var b = [UInt8](repeating: 0, count: n)
        guard sysctlbyname("kern.bootsessionuuid", &b, &n, nil, 0) == 0 else { return "?" }
        return String(decoding: b.prefix { $0 != 0 }, as: UTF8.self)
    }()

    static var existe: Bool {
        guard let t = try? String(contentsOf: onde, encoding: .utf8) else { return false }
        if t == ligacao { return true }
        log("marca de bloqueio de antes de o Mac reiniciar: ignorada")
        limpar()
        return false
    }
    static func marcar() {
        do {
            try FileManager.default.createDirectory(at: onde.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ligacao.write(to: onde, atomically: true, encoding: .utf8)
        } catch { log("marca de bloqueio: \(error.localizedDescription)") }
    }
    static func limpar() { try? FileManager.default.removeItem(at: onde) }
}
