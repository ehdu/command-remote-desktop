// Translates the letter typed on Windows into the key that produces it in the layout in use on the Mac.
import AppKit
import Carbon

struct Letters {
    struct Tap { let code: UInt16, shift: Bool, option: Bool }
    /// Each option is the sequence of taps that types the character (two, when it goes through an accent).
    private var table: [UInt16: [[Tap]]] = [:]

    init() {}

    /// Must run on the main thread (macOS requires it to read the layout).
    init(keyboardKind: UInt32) {
        guard let f = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(f, kTISPropertyUnicodeKeyLayoutData) else { return }
        let payload = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        payload.withUnsafeBytes { raw in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            func read(_ t: Tap, _ accent: inout UInt32) -> UInt16? {
                var s = [UniChar](repeating: 0, count: 4), n = 0
                let m: UInt32 = (t.shift ? 2 : 0) | (t.option ? 8 : 0)
                guard UCKeyTranslate(layout, t.code, UInt16(kUCKeyActionDown), m, keyboardKind, 0, &accent, 4, &n, &s) == noErr,
                      n == 1, s[0] >= 32, s[0] != 127, !(0xE000...0xF8FF).contains(s[0]) else { return nil }
                return s[0]
            }
            let numeric: Set<UInt16> = [65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92, 95]
            var accents: [Tap] = [], simple: [Tap] = []
            for (shift, option) in [(false, false), (true, false), (false, true), (true, true)] {
                for c in UInt16(0)..<128 where !numeric.contains(c) {
                    let t = Tap(code: c, shift: shift, option: option)
                    var a: UInt32 = 0
                    if let l = read(t, &a) { table[l, default: []].append([t]); if !option { simple.append(t) } } else if a != 0 { accents.append(t) }
                }
            }
            for a in accents {
                for t in simple {
                    var e: UInt32 = 0
                    _ = read(a, &e)
                    if let l = read(t, &e), e == 0, table[l] == nil { table[l] = [[a, t]] }
                }
            }
        }
    }

    /// Prefers the very key that was pressed, when it also types this letter on the Mac.
    func taps(_ letter: UInt16, _ physical: UInt16) -> [Tap]? {
        guard let l = table[letter] else { return nil }
        return l.first { $0.count == 1 && $0[0].code == physical } ?? l.first
    }
}
