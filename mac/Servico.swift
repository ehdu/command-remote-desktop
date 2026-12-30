// O servico do macOS (launchd) abre o app com a sessao e o reabre se ele cair. Isso so vale para a copia que o proprio servico abriu.
import Foundation

enum Servico {
    /// Ao liberar as permissoes, o macOS fecha o app e o reabre por fora do servico; abrir pelo Finder da no mesmo.
    /// Nesse caso, pede ao servico que abra o app. Devolve true se ele assumiu: esta copia deve sair.
    static func assumir(pasta: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"),
                        instalado: String = "/Applications/", registro: URL = registroInstalado) -> Bool {
        guard let nome = Bundle.main.bundleIdentifier, let eu = Bundle.main.executableURL?.resolvingSymlinksInPath(),
              ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] != nome else { return false }
        let plist = pasta.appendingPathComponent(nome + ".plist"), dominio = "gui/\(getuid())"
        let alvo = (NSDictionary(contentsOf: plist)?["ProgramArguments"] as? [String])?.first.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        if alvo != eu.path {
            // So a copia do instalador cria o servico ou o toma de outra. Uma recem-compilada abre normalmente.
            guard eu.path.hasPrefix(instalado) else { return false }
            let d: NSDictionary = ["Label": nome, "ProgramArguments": [eu.path], "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false],
                                   "ProcessType": "Interactive", "LimitLoadToSessionType": "Aqua", "StandardErrorPath": registro.path]
            do {
                try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
                try d.write(to: plist)
            } catch { return false }
            _ = launchctl("bootout", "\(dominio)/\(nome)")
            for _ in 0..<30 where launchctl("print", "\(dominio)/\(nome)") { usleep(100_000) } // a saida da copia antiga leva um instante
        }
        return launchctl("kickstart", "\(dominio)/\(nome)") || launchctl("bootstrap", dominio, plist.path)
    }

    /// Onde a copia do instalador escreve. Nao deixa crescer para sempre.
    static let registroInstalado = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Command Remote Desktop.log")
    /// Fica o fim, que e o que serve para descobrir um problema. O launchd abre o arquivo para acrescentar, entao da para encurtar com o app aberto.
    static func apararRegistro(_ u: URL = registroInstalado, maximo: Int = 2_000_000, fica: Int = 200_000) {
        let t = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
        guard t > maximo, let h = try? FileHandle(forReadingFrom: u) else { return }
        try? h.seek(toOffset: UInt64(t - fica))
        var fim = (try? h.readToEnd()) ?? Data()
        try? h.close()
        if let n = fim.firstIndex(of: 10) { fim = fim.suffix(from: n + 1) } // so linhas inteiras
        truncate(u.path, 0)
        let f = open(u.path, O_WRONLY | O_APPEND)
        guard f >= 0 else { return }
        _ = fim.withUnsafeBytes { write(f, $0.baseAddress, $0.count) }
        close(f)
    }

    private static func launchctl(_ partes: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = partes
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
