// Traduz a letra digitada no Windows para a tecla que produz essa letra no layout em uso no Mac.
import AppKit
import Carbon

struct Letras {
    struct Toque { let codigo: UInt16, shift: Bool, option: Bool }
    /// Cada opcao e a sequencia de toques que escreve o caractere (dois, quando passa por acento).
    private var tabela: [UInt16: [[Toque]]] = [:]

    init() {}

    /// Precisa rodar na thread principal (exigencia do macOS para ler o layout).
    init(tipoTeclado: UInt32) {
        guard let f = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(f, kTISPropertyUnicodeKeyLayoutData) else { return }
        let dados = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        dados.withUnsafeBytes { bruto in
            guard let layout = bruto.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            func ler(_ t: Toque, _ acento: inout UInt32) -> UInt16? {
                var s = [UniChar](repeating: 0, count: 4), n = 0
                let m: UInt32 = (t.shift ? 2 : 0) | (t.option ? 8 : 0)
                guard UCKeyTranslate(layout, t.codigo, UInt16(kUCKeyActionDown), m, tipoTeclado, 0, &acento, 4, &n, &s) == noErr,
                      n == 1, s[0] >= 32, s[0] != 127, !(0xE000...0xF8FF).contains(s[0]) else { return nil }
                return s[0]
            }
            let numerico: Set<UInt16> = [65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92, 95]
            var acentos: [Toque] = [], simples: [Toque] = []
            for (shift, option) in [(false, false), (true, false), (false, true), (true, true)] {
                for c in UInt16(0)..<128 where !numerico.contains(c) {
                    let t = Toque(codigo: c, shift: shift, option: option)
                    var a: UInt32 = 0
                    if let l = ler(t, &a) { tabela[l, default: []].append([t]); if !option { simples.append(t) } } else if a != 0 { acentos.append(t) }
                }
            }
            for a in acentos {
                for t in simples {
                    var e: UInt32 = 0
                    _ = ler(a, &e)
                    if let l = ler(t, &e), e == 0, tabela[l] == nil { tabela[l] = [[a, t]] }
                }
            }
        }
    }

    /// Prefere a propria tecla apertada, quando ela tambem escreve essa letra no Mac.
    func toques(_ letra: UInt16, _ fisica: UInt16) -> [Toque]? {
        guard let l = tabela[letra] else { return nil }
        return l.first { $0.count == 1 && $0[0].codigo == fisica } ?? l.first
    }
}
