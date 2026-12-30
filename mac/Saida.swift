// O que espera para sair pela rede, e o tamanho dos pedacos de arquivo. So contas, sem rede: por isso da para testar (Testes.swift).
import Foundation

/// Imagem e arquivo esperam aqui, e nao dentro da conexao: assim som, cursor e respostas passam na frente dos dois, e a imagem passa na frente dos arquivos.
struct FilaDeSaida {
    private var imagens: [Data] = [], arquivos: [Data] = [], seguidas = 0
    var temImagem: Bool { !imagens.isEmpty }
    mutating func imagem(_ p: Data) { imagens.append(p) }
    mutating func arquivo(_ p: Data) { arquivos.append(p) }
    /// De tantas em tantas imagens vai um pedaco de arquivo, para a copia nunca parar.
    mutating func tirar() -> Data? {
        if !imagens.isEmpty, arquivos.isEmpty || seguidas < 4 { seguidas = arquivos.isEmpty ? 0 : seguidas + 1; return imagens.removeFirst() }
        seguidas = 0
        return arquivos.isEmpty ? nil : arquivos.removeFirst()
    }
}

/// Tamanho de cada pedaco de arquivo. Ha sempre ate `janela` deles a caminho: numa rede lenta, pedacos grandes fariam fila na frente da imagem e do som.
/// Cresce ate a rede comecar a fazer fila e encolhe quando a fila passa disso. De cada rodada vale a volta mais rapida: a oscilacao da rede atrasa umas, a fila atrasa todas.
/// E a mesma conta de windows/Saida.cs.
final class Pedacos {
    static let janela = 8, menor = 8 * 1024, maior = 128 * 1024
    private var saidas: [Double] = [], normal = Double.infinity, melhor = Double.infinity, voltas = 0
    private(set) var tamanho = 16 * 1024

    func saiu(_ agora: Double) { saidas.append(agora) }
    func chegou(_ agora: Double) {
        guard !saidas.isEmpty else { return }
        let a = agora - saidas.removeFirst()
        normal = min(normal, a); melhor = min(melhor, a); voltas += 1
        guard voltas >= Self.janela else { return } // uma decisao por janela: antes disso, o que volta ainda e do tamanho anterior
        let fila = melhor - normal
        melhor = .infinity; voltas = 0
        if fila < 0.012 { tamanho = min(Self.maior, tamanho * 3 / 2) }
        else if fila < 0.03 { tamanho = min(Self.maior, tamanho * 11 / 10) }
        else if fila > 0.06 { tamanho = max(Self.menor, tamanho * 6 / 10) }
    }
}
