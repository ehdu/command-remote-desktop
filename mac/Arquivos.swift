// Copia de arquivos nos dois sentidos, em pedacos confirmados para nao atrasar o video.
import AppKit

struct ItemArq: Codable { var nome: String; var tam: Int64; var pasta: Bool }
/// imagem: um PNG que foi copiado como imagem, e nao como arquivo. Uma versao antiga ignora a marca e recebe o arquivo.
struct ListaArq: Codable { var id: UInt32; var itens: [ItemArq]; var imagem: Bool?; var segue: Bool? }

final class Transferencias {
    // Fila propria: abrir um arquivo pode esperar uma permissao do macOS, e a imagem e o teclado nao podem parar junto.
    private let fila = DispatchQueue(label: "command-remote.arquivos", qos: .userInitiated)
    private let enviar: (UInt8, Data) -> Void
    private let raiz = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.command-remote-desktop", isDirectory: true)
    private let fm = FileManager.default
    /// Poe os arquivos na area de transferencia do Mac e avisa o Windows.
    var aoColocar: ([NSURL], Data) -> Void = { _, _ in }
    var aoColocarImagem: (Data, Data) -> Void = { _, _ in }

    // recebendo do Windows
    private var rec: (lista: ListaArq, pasta: URL, i: Int, falta: Int64, h: FileHandle?)?
    // oferecido ao Windows
    private var oferta: (lista: ListaArq, urls: [URL])?
    private var proximaOferta: UInt32 = 1
    private var env: (o: (lista: ListaArq, urls: [URL]), id: UInt32, i: Int, h: FileHandle?, falta: Int64, voo: Int)?
    private var pedacos = Pedacos() // da copia que esta indo
    private var agora: Double { ProcessInfo.processInfo.systemUptime }

    init(enviar: @escaping (UInt8, Data) -> Void) {
        self.enviar = enviar
        // Limpa o que ficou de dias anteriores.
        let velhos = (try? fm.contentsOfDirectory(at: raiz, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for v in velhos where ((try? v.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now).timeIntervalSinceNow < -86400 { try? fm.removeItem(at: v) }
    }

    func parar() {
        fila.async { [self] in
            try? rec?.h?.close(); rec = nil
            try? env?.h?.close(); env = nil
            oferta = nil
        }
    }

    private func erro(_ t: String) { log("arquivos: \(t)"); enviar(Msg.arqErro, Data(t.utf8)) }

    func tratar(_ tipo: UInt8, _ d: Data) { fila.async { self.fazer(tipo, d) } }

    private func fazer(_ tipo: UInt8, _ d: Data) {
        switch tipo {
        case Msg.arqInicio: comecar(d)
        case Msg.arqDados where d.count >= 4: gravar(d.u32(0), d.dropFirst(4))
        case Msg.arqFim where d.count == 4: terminar(d.u32(0))
        case Msg.arqAck where d.count == 4: if env?.id == d.u32(0) { pedacos.chegou(agora); env!.voo -= 1; bombear() }
        case Msg.arqPedir where d.count == 4:
            guard let o = oferta, o.lista.id == d.u32(0) else { erro(Idioma.aviso("Esses arquivos não estão mais copiados no Mac.")); return }
            try? env?.h?.close()
            env = (o, o.lista.id, -1, nil, 0, 0); pedacos = Pedacos()
            bombear()
        case Msg.arqCancelar:
            try? env?.h?.close(); env = nil
            if let r = rec { try? r.h?.close(); try? fm.removeItem(at: r.pasta); rec = nil }
        default: break
        }
    }

    // MARK: Windows -> Mac

    private func comecar(_ d: Data) {
        try? rec?.h?.close(); rec = nil
        guard let l = try? JSONDecoder().decode(ListaArq.self, from: d) else { erro(Idioma.aviso("Lista de arquivos inválida.")); return }
        let pasta = raiz.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: pasta, withIntermediateDirectories: true)
            for i in l.itens {
                let partes = i.nome.split(separator: "/", omittingEmptySubsequences: false)
                guard i.tam >= 0, !partes.isEmpty, !partes.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.contains("\0") }) else { erro(Idioma.aviso("Nome de arquivo inválido.")); return }
            }
            let livre = (try? raiz.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
            guard l.itens.reduce(0, { $0 + $1.tam }) < livre else { try? fm.removeItem(at: pasta); erro(Idioma.aviso("Não há espaço no Mac.")); return }
            rec = (l, pasta, -1, 0, nil)
            try avancar()
        } catch { rec = nil; erro(error.localizedDescription) }
    }

    /// Abre o proximo arquivo com conteudo, criando pastas e arquivos vazios no caminho.
    private func avancar() throws {
        while var r = rec, r.falta == 0 {
            try r.h?.close(); r.h = nil
            r.i += 1
            guard r.i < r.lista.itens.count else { rec = r; return }
            let item = r.lista.itens[r.i], u = r.pasta.appendingPathComponent(item.nome)
            if item.pasta { try fm.createDirectory(at: u, withIntermediateDirectories: true) } else {
                try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard fm.createFile(atPath: u.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
                if item.tam > 0 { r.h = try FileHandle(forWritingTo: u); r.falta = item.tam }
            }
            rec = r
        }
    }

    private func gravar(_ id: UInt32, _ dados: Data) {
        guard rec?.lista.id == id else { return }
        var d = dados
        do {
            while !d.isEmpty {
                guard let h = rec?.h, let falta = rec?.falta, falta > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let n = Int(min(Int64(d.count), falta))
                try h.write(contentsOf: d.prefix(n))
                d = d.dropFirst(n)
                rec!.falta -= Int64(n)
                if rec!.falta == 0 { try avancar() }
            }
            enviar(Msg.arqAckMac, id4(id))
        } catch { try? rec?.h?.close(); rec = nil; erro(Idioma.aviso("Falha ao gravar no Mac:") + " \(error.localizedDescription)") }
    }

    private func terminar(_ id: UInt32) {
        guard let r = rec, r.lista.id == id else { return }
        rec = nil
        guard r.i >= r.lista.itens.count else { try? r.h?.close(); erro(Idioma.aviso("A cópia chegou incompleta.")); return }
        let topo = r.lista.itens.filter { !$0.nome.contains("/") }.map { r.pasta.appendingPathComponent($0.nome) as NSURL }
        log("arquivos recebidos: \(r.lista.itens.count)")
        if r.lista.imagem == true, let u = topo.first as URL?, let png = try? Data(contentsOf: u) { try? fm.removeItem(at: r.pasta); aoColocarImagem(png, id4(id)) } else { aoColocar(topo, id4(id)) }
    }

    // MARK: Mac -> Windows

    /// Copiaram uma imagem no Mac: vira um PNG temporario e segue como os arquivos.
    func oferecerImagem(_ dados: Data) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            guard let png = Imagens.png(dados) else { return }
            let pasta = raiz.appendingPathComponent(UUID().uuidString, isDirectory: true), u = pasta.appendingPathComponent(Idioma.aviso("Imagem") + ".png")
            do {
                try fm.createDirectory(at: pasta, withIntermediateDirectories: true)
                try png.write(to: u)
                oferecer([u], imagem: true)
            } catch { log("imagem copiada: \(error.localizedDescription)") }
        }
    }

    /// Copiaram arquivos no Mac: avisa o Windows, sem mandar o conteudo ainda.
    func oferecer(_ urls: [URL], imagem: Bool? = nil) {
        DispatchQueue.global().async {
            var itens: [ItemArq] = [], caminhos: [URL] = []
            let chaves: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
            func somar(_ u: URL, _ nome: String) {
                guard itens.count <= 20000, let v = try? u.resourceValues(forKeys: chaves), v.isSymbolicLink != true else { return }
                if v.isDirectory == true {
                    itens.append(ItemArq(nome: nome, tam: 0, pasta: true)); caminhos.append(u)
                    for f in (try? self.fm.contentsOfDirectory(at: u, includingPropertiesForKeys: Array(chaves))) ?? [] {
                        somar(f, nome + "/" + f.lastPathComponent.precomposedStringWithCanonicalMapping)
                    }
                } else if v.isRegularFile == true {
                    itens.append(ItemArq(nome: nome, tam: Int64(v.fileSize ?? 0), pasta: false)); caminhos.append(u)
                }
            }
            for u in urls { somar(u, u.lastPathComponent.precomposedStringWithCanonicalMapping) }
            self.fila.async {
                guard !itens.isEmpty else { return }
                guard itens.count <= 20000 else { self.erro(Idioma.aviso("Arquivos demais para copiar de uma vez.")); return }
                let l = ListaArq(id: self.proximaOferta, itens: itens, imagem: imagem, segue: true)
                self.proximaOferta += 1
                self.oferta = (l, caminhos)
                if let j = try? JSONEncoder().encode(l) { self.enviar(Msg.arqOferta, j) }
            }
        }
    }

    private func bombear() {
        do {
            while var e = env, e.voo < Pedacos.janela {
                let o = e.o // a copia que pediram, mesmo que ja tenham copiado outra coisa
                while e.falta == 0 {
                    try e.h?.close(); e.h = nil
                    e.i += 1
                    if e.i >= o.lista.itens.count { env = nil; log("arquivos enviados: \(o.lista.itens.count)"); enviar(Msg.arqFimMac, id4(e.id)); return }
                    let item = o.lista.itens[e.i]
                    if !item.pasta && item.tam > 0 { e.h = try FileHandle(forReadingFrom: o.urls[e.i]); e.falta = item.tam }
                }
                guard let b = try e.h?.read(upToCount: Int(min(e.falta, Int64(pedacos.tamanho)))), !b.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                e.falta -= Int64(b.count)
                e.voo += 1
                env = e
                pedacos.saiu(agora)
                enviar(Msg.arqDadosMac, id4(e.id) + b)
            }
        } catch { try? env?.h?.close(); env = nil; erro(Idioma.aviso("Falha ao ler no Mac:") + " \(error.localizedDescription)") }
    }

    private func id4(_ v: UInt32) -> Data { var d = Data(); d.põe(v); return d }
}
