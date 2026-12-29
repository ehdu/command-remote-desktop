// Bloqueio do Mac e monitor apagado.
import AppKit

enum Privacidade {
    static func bloqueado() -> Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    /// O mesmo que o menu Apple > Bloquear Tela. `pronto` diz se bloqueou mesmo.
    static func bloquear(_ fila: DispatchQueue, _ pronto: @escaping (Bool) -> Void) {
        #if TESTE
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
