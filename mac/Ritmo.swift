// O ritmo da imagem: mede a rede pelas confirmacoes do Windows e decide quando mandar um quadro e com que qualidade.
// Nao conhece rede nem video, so numeros: por isso da para testar com redes simuladas (Testes.swift).
import Foundation

final class Ritmo {
    /// Trocavel nos testes.
    var agora: () -> Double = { ProcessInfo.processInfo.systemUptime }
    private var emVoo = 0
    // Hora de saida de cada quadro sem confirmacao, e quanto demoraram os ultimos: e assim que se ve a rede encher.
    private var saidas: [(quando: Double, bytes: Int, livre: Bool)] = [], entregues = 0, sondando = true, sozinho = false, baseVista = 0.0, pico = 0
    private var atrasos: [Double] = [], mandados = 0, ultimaQueda = 0.0, quedas = 0, antesDaQueda = 0
    private(set) var capacidade = 0.0, menorAtraso = 1.0
    private var pulados = 0, puladosTotal = 0, puladosMedindo = 0, puladosSemSaida = 0
    private var menorRecente = 1.0 // menor atraso desde a ultima vez que o normal da rede foi confirmado

    /// Outra pessoa conectou, talvez por outra rede: esquece o que mediu.
    func recomecar() {
        emVoo = 0; pulados = 0; menorRecente = 1; puladosMedindo = 0; puladosSemSaida = 0
        atrasos = []; saidas = []; menorAtraso = 1; mandados = 0; entregues = 0; sondando = true; sozinho = false; quedas = 0; antesDaQueda = 0; pico = 0; capacidade = 0
    }
    /// A tela mudou de tamanho: o que estava a caminho nao conta mais.
    func esvaziar() { emVoo = 0; saidas = [] }
    /// A imagem voltou depois de uma pausa.
    func retomar() { atrasos = []; baseVista = agora() }

    /// `esperandoSair`: ainda ha imagem que nem entrou na rede.
    func podeEnviar(esperandoSair: Bool) -> Bool {
        let agora = self.agora()
        var espera = saidas.first.map { agora - $0.quando } ?? 0
        if espera > 8 { emVoo = 0; saidas = []; espera = 0 }
        // Se o quadro mais antigo ja espera demais, a rede esta cheia: mandar outro so aumentaria o atraso.
        if sondando ? emVoo > 0 : emVoo >= 30 || espera > menorAtraso + 0.08 {
            pulados += 1; puladosTotal += 1
            if sondando { puladosMedindo += 1 } else if esperandoSair { puladosSemSaida += 1 }
            return false
        }
        sozinho = sondando
        emVoo += 1
        return true
    }
    /// O quadro pedido nao vai mais sair.
    func desistiu() { emVoo = max(0, emVoo - 1) }
    func saiu(_ bytes: Int) {
        saidas.append((agora(), bytes, saidas.isEmpty))
        mandados += bytes
    }
    /// O Windows recebeu o quadro mais antigo.
    func confirmado() {
        emVoo = max(0, emVoo - 1)
        if !saidas.isEmpty {
            let agora = self.agora(), q = saidas.removeFirst(), a = agora - q.quando
            atrasos.append(a)
            menorRecente = min(menorRecente, a)
            entregues += q.bytes
            // Quadro grande que viajou sem fila na frente: o tempo a mais que ele levou diz quanto a rede entrega.
            if !sondando, q.livre, q.bytes > 60_000, a - menorAtraso > max(0.006, a / 8) { // diferenca pequena demais nao mede nada
                let v = Double(q.bytes) * 8 / (a - menorAtraso)
                capacidade = capacidade == 0 ? v : capacidade + (v - capacidade) * (v > capacidade ? 0.5 : 0.3)
            }
            // Quadro que viajou sozinho mostra o atraso real da rede, sem fila.
            if sondando && sozinho { sondando = false; menorAtraso = a; baseVista = agora; menorRecente = 1 }
            else if a < menorAtraso * 1.1 { menorAtraso = min(a, menorAtraso); baseVista = agora; menorRecente = 1 }
        }
    }

    /// Chamado 4 vezes por segundo. Devolve a nova qualidade, se for para mudar.
    func ajustar(bitrate: Int, limite: Int) -> Int? {
        defer { pulados = 0; mandados = 0; entregues = 0; atrasos.removeAll(keepingCapacity: true) }
        // Quadro que saiu e nao foi confirmado tambem conta: e o primeiro sinal de rede travada.
        let agora = self.agora()
        var pior = atrasos.isEmpty ? 0 : atrasos.reduce(0, +) / Double(atrasos.count)
        if let s = saidas.first { pior = max(pior, agora - s.quando) }
        pico = max(entregues, pico * 9 / 10)
        if sondando { return nil }
        // Faz tempo que nao se ve a rede vazia: esvazia por um instante e mede de novo.
        // Se algum quadro passou quase sem fila, ele ja mostrou o normal da rede, e nao e preciso segurar a imagem.
        if agora - baseVista > 10 && !atrasos.isEmpty {
            if menorRecente < menorAtraso + 0.015 { menorAtraso = menorRecente; baseVista = agora; menorRecente = 1 }
            else { sondando = true; sozinho = false; return nil }
        }
        let folga = pior - menorAtraso, fora = menorAtraso > DE_FORA
        let calma = folga < 0.025 && mandados * 32 < bitrate / 4
        if fora, capacidade > 0 {
            // Rede de fora ja medida: nunca passa do que ela mostrou entregar. Com a tela calma, descansa na metade disso, para a proxima troca sair leve.
            let teto = max(6_000_000, Int(capacidade * 0.8)), descanso = min(limite, max(6_000_000, Int(min(capacidade, 200_000_000) * 0.4)))
            if bitrate > teto { return max(teto, bitrate * 85 / 100) }
            if calma, pulados == 0 { // quadro pulado e rede cheia, e nao calma
                if bitrate > descanso { return max(descanso, bitrate * 93 / 100) }
                else if agora - ultimaQueda > 2 { return min(descanso, bitrate * 120 / 100) }
                return nil
            }
            if folga < 0.025, pulados == 0, bitrate >= teto { return nil }
        } else if fora, calma, bitrate > 6_000_000 {
            return max(6_000_000, bitrate * 93 / 100)
        }
        if folga > 0.06 || pulados > 2 {
            // Desce para perto do que a rede de fato entregou, no maximo a cada 0,4 s.
            guard agora - ultimaQueda > 0.4 else { return nil }
            // Uma travada isolada (pacote perdido) corta pouco; fila que continua cheia corta bastante.
            quedas = agora - ultimaQueda < 0.9 ? quedas + 1 : 0
            if quedas == 0 { antesDaQueda = bitrate }
            // Fila que nao esvazia: o que chegou do outro lado e o que cabe.
            else if capacidade > 0 { capacidade = min(capacidade, max(3_000_000, Double(pico) * 32 * 1.2)) }
            ultimaQueda = agora
            return quedas == 0 ? bitrate * 85 / 100 : min(bitrate, max(bitrate * 60 / 100, pico * 32 * 8 / 10))
        } else if folga < 0.025, agora - ultimaQueda > 0.7 {
            // Volta depressa ate perto de onde estava; dali em diante, so sobe se a rede for de casa ou se o limite estiver em uso.
            if bitrate < antesDaQueda * (quedas == 0 ? 95 : 70) / 100 { return bitrate * 108 / 100 }
            else if !fora && pior < 0.03 || mandados * 32 > bitrate / 2 { return bitrate * 105 / 100 }
        }
        return nil
    }

    /// Para o registro; zera as contagens.
    func resumo() -> String {
        defer { puladosTotal = 0; puladosMedindo = 0; puladosSemSaida = 0 }
        return "pulados=\(puladosTotal) medindo=\(puladosMedindo) semsaida=\(puladosSemSaida) rede=\(Int(menorAtraso * 1000))ms cabe=\(Int(capacidade / 1_000_000))M"
    }
}
