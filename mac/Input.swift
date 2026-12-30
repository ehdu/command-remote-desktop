// Mouse and keyboard that come from Windows.
import AppKit
import Carbon
import IOKit.hidsystem

final class Input {
    private let source = CGEventSource(stateID: .hidSystemState)
    private var pos = CGPoint.zero
    private var buttons = Set<UInt8>()
    private var keys = Set<UInt16>()
    private var swapped: [UInt16: UInt16] = [:] // Windows key -> Mac key that typed the letter
    var letters = Letters()
    var keyboardKind: UInt32 { UInt32(source?.keyboardType ?? 0) }
    /// Only for the test: receives the events instead of sending them to the system.
    var offset: ((CGEvent) -> Void)?
    private var lastClick = (moment: 0.0, location: CGPoint.zero, button: UInt8(0), factor: Int64(0))

    private static let modifiers: [UInt16: CGEventFlags] = [
        55: .maskCommand, 54: .maskCommand, 56: .maskShift, 60: .maskShift,
        58: .maskAlternate, 61: .maskAlternate, 59: .maskControl, 62: .maskControl,
    ]
    private static let all: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
    /// Mark of which side (left or right) each modifier was pressed on.
    static let sides: [UInt16: UInt64] = [59: 0x1, 56: 0x2, 60: 0x4, 55: 0x8, 54: 0x10, 58: 0x20, 61: 0x40, 62: 0x2000]
    /// A source separate from the Mac's state: tells the marks a key has built in (arrows and F1 carry the Globe one).
    private let clean = CGEventSource(stateID: .privateState)
    private static let builtInFlags: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]
    private var flags: CGEventFlags {
        keys.reduce(into: CGEventFlags()) { f, t in if let m = Self.modifiers[t] { f.insert(m) } }
    }

    private func point(_ x: UInt16, _ y: UInt16) -> CGPoint {
        let r = CGDisplayBounds(CGMainDisplayID())
        return CGPoint(x: r.minX + CGFloat(x) / 65535 * (r.width - 1), y: r.minY + CGFloat(y) / 65535 * (r.height - 1))
    }

    private func send(_ e: CGEvent?) {
        guard let e else { return }
        // The event is born with what the Mac thinks is pressed. A Globe (fn) key stuck there would turn "A" into a Dock shortcut.
        var f = e.flags.subtracting(Self.all).subtracting(Self.builtInFlags)
        f = CGEventFlags(rawValue: f.rawValue & ~Self.sides.values.reduce(0, |))
        if [.keyDown, .keyUp].contains(e.type),
           let n = CGEvent(keyboardEventSource: clean, virtualKey: UInt16(e.getIntegerValueField(.keyboardEventKeycode)), keyDown: true) {
            f.formUnion(n.flags.intersection(Self.builtInFlags))
        }
        f = CGEventFlags(rawValue: keys.reduce(f.rawValue) { $0 | (Self.sides[$1] ?? 0) })
        e.flags = f.union(flags)
        if caps { e.flags.insert(.maskAlphaShift) } else { e.flags.remove(.maskAlphaShift) }
        if let offset { offset(e) } else { e.post(tap: .cghidEventTap) }
    }

    func moveTo(_ x: UInt16, _ y: UInt16) {
        let created = point(x, y)
        let kind: CGEventType = buttons.contains(0) ? .leftMouseDragged : buttons.contains(1) ? .rightMouseDragged
            : buttons.contains(2) ? .otherMouseDragged : .mouseMoved
        let b: CGMouseButton = buttons.contains(0) ? .left : buttons.contains(1) ? .right : buttons.contains(2) ? .center : .left
        let e = CGEvent(mouseEventSource: source, mouseType: kind, mouseCursorPosition: created, mouseButton: b)
        e?.setIntegerValueField(.mouseEventDeltaX, value: Int64(created.x - pos.x))
        e?.setIntegerValueField(.mouseEventDeltaY, value: Int64(created.y - pos.y))
        pos = created
        send(e)
    }

    var pointer: CGPoint { pos }
    var anyPressed: Bool { !buttons.isEmpty }
    func tap(_ code: CGKeyCode, _ m: CGEventFlags = []) {
        for d in [true, false] { let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: d); e?.flags = m; send(e) }
    }
    func paste() { tap(9, .maskCommand) }
    /// Goes back to the point of a click that was held.
    func goBack(a p: CGPoint) { pos = p; send(CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)) }

    func button(_ b: UInt8, _ pressed: Bool) {
        guard b < 5 else { return } // 3 and 4 are the side buttons: they go as they are, and macOS applies whatever is set in Settings
        if pressed { buttons.insert(b) } else { guard buttons.remove(b) != nil else { return } }
        if pressed {
            let nowTime = ProcessInfo.processInfo.systemUptime
            let near = hypot(pos.x - lastClick.location.x, pos.y - lastClick.location.y) < 5
            let followed = b == lastClick.button && near && nowTime - lastClick.moment < NSEvent.doubleClickInterval
            lastClick = (nowTime, pos, b, followed ? lastClick.factor + 1 : 1)
        }
        let kinds: [(CGEventType, CGEventType, CGMouseButton)] = [
            (.leftMouseDown, .leftMouseUp, .left), (.rightMouseDown, .rightMouseUp, .right), (.otherMouseDown, .otherMouseUp, .center),
        ]
        let t = kinds[min(Int(b), 2)]
        let e = CGEvent(mouseEventSource: source, mouseType: pressed ? t.0 : t.1, mouseCursorPosition: pos, mouseButton: t.2)
        if b > 2 { e?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(b)) }
        e?.setIntegerValueField(.mouseEventClickState, value: lastClick.factor)
        send(e)
    }

    func wheel(_ dx: Int16, _ dy: Int16) {
        send(CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0))
    }

    private var caps = false
    private lazy var hid: io_connect_t = {
        var c: io_connect_t = 0
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        IOServiceOpen(s, mach_task_self_, UInt32(kIOHIDParamConnectType), &c)
        IOObjectRelease(s)
        return c
    }()

    /// macOS ignores a simulated Caps Lock; the state has to be set directly in the system.
    private func toggleCaps() {
        IOHIDGetModifierLockState(hid, Int32(kIOHIDCapsLockState), &caps)
        caps.toggle()
        IOHIDSetModifierLockState(hid, Int32(kIOHIDCapsLockState), caps)
    }

    // The password stays only in memory, while someone is connected.
    var loginPassword: [UInt16] = []
    private var unlocking = false
    var locked: () -> Bool = { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    private func isReady(_ l: UInt16) {
        for pressed in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: pressed)
            e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [l])
            send(e)
        }
    }

    /// As in Remote Desktop: whoever connected already gave the password, so it unlocks the Mac.
    /// The first try is fast; if the field was not ready yet, it clears and repeats once, calmly.
    func unlock(_ queue: DispatchQueue, _ stillValid: @escaping () -> Bool, _ end: @escaping () -> Void = {}) {
        guard !loginPassword.isEmpty, locked(), stillValid() else { end(); return }
        unlocking = true
        let beginning = ProcessInfo.processInfo.systemUptime
        func finish(_ tries: Int) {
            unlocking = false
            log("automatic unlock: \(locked() ? "failed" : "ok") attempts=\(tries) in \(Int((ProcessInfo.processInfo.systemUptime - beginning) * 1000))ms")
            end()
        }
        func attempt(_ tries: Int) {
            // Backspace makes the password field appear; the second time, it also erases what was left of the first.
            for _ in 0..<(tries == 1 ? 1 : loginPassword.count + 1) { keyCode(51, true); keyCode(51, false) }
            func verify(_ n: Int) {
                guard stillValid() else { unlocking = false; end(); return }
                if !locked() { finish(tries); return }
                if n < (tries == 1 ? 40 : 60) { queue.asyncAfter(deadline: .now() + 0.05) { verify(n + 1) }; return }
                if tries == 1 { attempt(2) } else { finish(tries) }
            }
            func followUp(_ i: Int) {
                guard stillValid() else { unlocking = false; end(); return }
                guard locked(), i <= loginPassword.count else { finish(tries); return }
                if i < loginPassword.count { isReady(loginPassword[i]); queue.asyncAfter(deadline: .now() + (tries == 1 ? 0.01 : 0.02)) { followUp(i + 1) }; return }
                keyCode(36, true); keyCode(36, false)
                verify(0)
            }
            queue.asyncAfter(deadline: .now() + (tries == 1 ? 0.25 : 0.6)) { followUp(0) }
        }
        attempt(1)
    }

    /// On the locked screen only the finished character goes, without Shift: there, a simulated Shift disturbs the password field.
    private func lockedLetter(_ texts: [UInt16]) {
        IOHIDGetModifierLockState(hid, Int32(kIOHIDCapsLockState), &caps)
        for var l in texts {
            if caps, let u = Unicode.Scalar(l) {
                let c = String(u), swap = c == c.lowercased() ? c.uppercased() : c.lowercased()
                if swap.utf16.count == 1 { l = swap.utf16.first! }
            }
            isReady(l)
        }
    }

    /// The letter that came out on Windows. The layouts can differ (US International there, ABNT2 here), so the position is not enough.
    func letter(_ physical: UInt16, _ texts: [UInt16]) {
        if unlocking { return }
        if keys.isDisjoint(with: [55, 54, 59, 62]), locked() { lockedLetter(texts); return }
        for (i, l) in texts.enumerated() {
            guard let taps = letters.taps(l, physical) else {
                // The Mac layout does not have this letter: the finished character goes.
                for pressed in [true, false] {
                    let e = CGEvent(keyboardEventSource: source, virtualKey: physical, keyDown: pressed)
                    e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [l])
                    send(e)
                }
                continue
            }
            for (j, t) in taps.enumerated() {
                let realOnes = keys.intersection([56, 60, 58, 61])
                let isRight = !realOnes.isDisjoint(with: [56, 60]) == t.shift && !realOnes.isDisjoint(with: [58, 61]) == t.option
                if !isRight {
                    for m in realOnes { keyCode(m, false) }
                    if t.shift { keyCode(56, true) }
                    if t.option { keyCode(58, true) }
                }
                keyCode(t.code, true)
                if i == texts.count - 1 && j == taps.count - 1 {
                    if let before = swapped[physical], before != t.code { keyCode(before, false) }
                    swapped[physical] = t.code
                } else { keyCode(t.code, false) }
                if !isRight {
                    if t.shift { keyCode(56, false) }
                    if t.option { keyCode(58, false) }
                    for m in realOnes { keyCode(m, true) }
                }
            }
        }
    }

    /// Key as it came from Windows; on release, it releases the one that was really pressed.
    func windowsKey(_ code: UInt16, _ pressed: Bool) {
        if pressed {
            if unlocking { return }
            if Self.modifiers[code] != nil && keys.contains(code) { return } // Windows repeats a held Shift; a Mac keyboard does not
            if [56, 60, 58, 61].contains(code), locked() { return } // there, simulated Shift and Option disturb the password field
            keyCode(code, true)
            return
        }
        let real = swapped.removeValue(forKey: code) ?? code
        if keys.contains(real) { keyCode(real, false) } // an accent waiting for its letter never pressed anything
    }

    func keyCode(_ code: UInt16, _ pressed: Bool) {
        if code == 57 { if pressed && !keys.contains(57) { toggleCaps(); keys.insert(57) } else if !pressed { keys.remove(57) }; return }
        if pressed { keys.insert(code) } else { keys.remove(code) }
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: pressed)
        if Self.modifiers[code] != nil || code == 63 { e?.type = .flagsChanged }
        send(e)
    }

    /// If the Globe (fn) key got stuck on the Mac, releases it.
    func releaseGlobe() {
        guard CGEventSource.keyState(.hidSystemState, key: 63) else { return }
        keyCode(63, false)
        log("Globe key was stuck: released")
    }

    /// On disconnecting, nothing may stay stuck.
    func releaseAll() {
        IOHIDGetModifierLockState(hid, Int32(kIOHIDCapsLockState), &caps)
        swapped = [:]; loginPassword = []; unlocking = false
        for t in keys { keyCode(t, false) }
        for b in buttons { button(b, false) }
    }
}
