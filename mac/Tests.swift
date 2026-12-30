// Tests that run inside the test copy. Called by test.sh; none of this goes into the real app.
#if TESTING
import AppKit

/// A pretend network, with a pretend clock: seconds of picture go by in an instant and always give the same result.
private final class SimulatedNetwork {
    let r = Pacing(); var nowTime = 1000.0, bitrate = 20_000_000, limit = BITRATE_MAX
    var fits: Double, outbound: Double, stalled = false // bits per second; seconds of round trip
    private var free = 0.0, arrivals: [Double] = [], adjustment = 1000.25, frames = 0
    private(set) var sent = 0, delay = 0.0, average = 0
    init(_ fits: Double, _ outbound: Double) { self.fits = fits; self.outbound = outbound; r.nowTime = { [unowned self] in nowTime }; r.restart() }
    /// Runs and measures only this stretch. `full`: how much of the bitrate the picture uses (1 = screen changing non-stop).
    func run(_ seconds: Double, full: Double = 1) {
        var sum = 0.0, rounds = 0; sent = 0; delay = 0
        for _ in 0..<Int(seconds * 60) {
            // Each confirmation arrives at its own time, and not only at the next frame. A stalled network delays, but loses nothing.
            let before = nowTime, frame = before + 1.0 / 60
            while !stalled, let c = arrivals.first, c <= frame { arrivals.removeFirst(); nowTime = max(nowTime, c); r.confirmed() }
            nowTime = frame; frames += 1
            if r.canSend(waitingToLeave: false) {
                // Every 2 s, a window switch: a much larger frame.
                let b = max(200, Int(Double(bitrate) / 480 * full * (frames % 120 < 2 ? 6 : 1))); r.left(b); sent += 1
                free = max(free, nowTime) + Double(b) * 8 / fits
                arrivals.append(free + outbound); delay = max(delay, free + outbound - nowTime)
            }
            if nowTime >= adjustment { adjustment += 0.25; if let n = r.adjust(bitrate: bitrate, limit: limit) { bitrate = min(max(n, BITRATE_MIN), limit) } }
            sum += Double(bitrate); rounds += 1
        }
        average = Int(sum / Double(rounds))
    }
    func present(_ name: String) { print("network \(name): \(average / 1000)k, \(sent) frames, delay up to \(Int(delay * 1000))ms") }
}

private func testSendQueue(_ check: (String, Bool) -> Void) {
    func leaves(_ signsIn: String) -> String {
        var f = SendQueue(), s = ""
        for c in signsIn { if c.isNumber { f.picture(Data(String(c).utf8)) } else { f.file(Data(String(c).utf8)) } }
        while let p = f.take() { s += String(decoding: p, as: UTF8.self) }
        return s
    }
    check("pictures go ahead of files", leaves("ab12") == "12ab")
    check("many pictures do not stop the copy", leaves("ab123456789") == "1234a5678b9")
    /// A 20 s copy through a pretend network: how long the queue delays the others, in seconds, and how much of the network was used.
    func copyItems(_ fits: Double, _ outbound: Double) -> (queue: Double, usage: Double, length: Int) {
        let p = ChunkPacer(); var flight: [Double] = [], nowTime = 0.0, free = 0.0, bits = 0.0, queue = 0.0
        while nowTime < 20 {
            while flight.count < ChunkPacer.window {
                let b = Double(p.length * 8); p.left(nowTime)
                free = max(free, nowTime) + b / fits; flight.append(free + outbound)
                if nowTime > 10 { bits += b; queue = max(queue, free - nowTime) }
            }
            nowTime = flight.removeFirst(); p.didArrive(nowTime)
        }
        return (queue, bits / 10 / fits, p.length)
    }
    let slow = copyItems(10e6, 0.04), outside = copyItems(50e6, 0.013), home = copyItems(900e6, 0.002)
    check("slow network uses small chunks", slow.queue < 0.1 && slow.usage > 0.9)
    check("copy from outside does not delay the mouse", outside.queue < 0.06 && outside.usage > 0.9)
    check("home network uses the largest chunk", home.length == ChunkPacer.largest && home.usage > 0.9)
}

/// An interrupted copy leaves no piece on disk, and the old ones go away without reopening the app.
private func testCleanup(_ check: (String, Bool) -> Void) {
    let t = FileTransfers { _, _ in }, fm = FileManager.default
    defer { try? fm.removeItem(at: t.root) }
    func folders() -> [String] { t.waitFor(); return ((try? fm.contentsOfDirectory(atPath: t.root.path)) ?? []).filter { $0 != "espera" } }
    func id(_ n: UInt32) -> Data { var d = Data(); d.appendBE(n); return d }
    func begin(_ n: UInt32) { t.handle(Msg.fileStart, try! JSONEncoder().encode(FileList(id: n, items: [FileItem(name: "a.bin", size: 10, folder: false)]))); t.handle(Msg.fileData, id(n) + Data(count: 4)) }
    func whole(_ n: UInt32) { begin(n); t.handle(Msg.fileData, id(n) + Data(count: 6)); t.handle(Msg.fileEnd, id(n)) }
    begin(1); check("a copy in progress has a folder", folders().count == 1)
    t.clear(.now + 90000); check("cleanup leaves the incoming copy alone", folders().count == 1)
    t.stopAll(); check("a drop during the copy leaves no piece", folders().isEmpty)
    begin(2); t.handle(Msg.fileCancel, Data()); check("cancelling leaves no piece", folders().isEmpty)
    begin(3); t.handle(Msg.fileEnd, id(3)); check("an incomplete copy leaves no piece", folders().isEmpty)
    begin(4); begin(5); check("a new copy discards the stalled one", folders().count == 1); t.stopAll()
    whole(6); let firstOne = folders(); whole(7); check("whole copies stay", firstOne.count == 1 && folders().count == 2)
    t.clear(.now + 1800); check("recent ones stay", folders().count == 2)
    t.clear(.now + 7200); check("only the last one can still be pasted", folders().count == 1 && folders() != firstOne)
    t.clear(.now + 90000); check("after a day, not even that one", folders().isEmpty)
}

private func testSpot(_ check: (String, Bool) -> Void) {
    typealias L = PasteMenu.Spot
    let me = AXUIElementCreateApplication(getpid()), other = AXUIElementCreateApplication(1), created = AXUIElementCreateSystemWide()
    let a = L(program: 9, role: "AXGroup", id: "list", caption: "", window: "Downloads", finder: true, element: me, ownerForm: me)
    func with(_ f: (inout L) -> Void) -> L { var b = a; b.element = created; f(&b); return b }
    check("element rebuilt in the same window", PasteMenu.same(a, with { _ in }))
    check("another folder in Finder", !PasteMenu.same(a, with { $0.window = "Desktop"; $0.element = me }))
    check("another window with the same name", !PasteMenu.same(a, with { $0.ownerForm = other }))
    check("another program", !PasteMenu.same(a, with { $0.program = 8 }))
    check("another field of the window", !PasteMenu.same(a, with { $0.id = "search" }))
    check("a menu in front", !PasteMenu.same(a, with { $0.role = "AXMenuItem" }))
    var b = a, c = a; b.finder = false; c.finder = false; c.window = "(1) Mail"
    check("a title that changes by itself outside Finder", PasteMenu.same(b, c))
}

/// Windows changes the ceiling in the middle of the session, when the network gets worse or better.
private func testLimit(_ check: (String, Bool) -> Void) {
    let v = Video(queue: DispatchQueue(label: "test"))
    v.setLimit(6, begin: true); check("starts within the limit", v.bitrate == 6_000_000)
    v.setLimit(80, begin: true); check("starts at the initial value", v.bitrate == 20_000_000)
    v.setBitrate(3_000_000); v.setLimit(12); check("lowering the limit does not raise the quality", v.bitrate == 3_000_000)
    v.setLimit(2); check("a lower limit applies at once", v.bitrate == 2_000_000)
    v.setLimit(80); v.setBitrate(50_000_000); v.setLimit(80); check("raising the limit does not drop the quality", v.bitrate == 50_000_000)
}

private func testPacing(_ check: (String, Bool) -> Void) {
    let home = SimulatedNetwork(1e9, 0.002)
    home.run(30); home.run(10); home.present("home")
    check("home network reaches the highest quality", home.average > 75_000_000 && home.sent > 570)
    let limited = SimulatedNetwork(1e9, 0.002); limited.limit = 25_000_000
    limited.run(30); check("respects the chosen limit", limited.bitrate <= 25_000_000 && limited.average > 20_000_000)
    let slow = SimulatedNetwork(10e6, 0.04)
    slow.run(30); slow.run(20); slow.present("slow")
    check("slow network: fits in it and does not lag", slow.average > 4_000_000 && slow.average < 11_000_000 && slow.delay < 0.3 && slow.sent > 600)
    let worsening = SimulatedNetwork(200e6, 0.03)
    worsening.run(20); worsening.fits = 8e6; worsening.run(1); worsening.run(1); worsening.present("right after getting worse")
    check("worsening network: reacts within a second", worsening.average < 50_000_000)
    check("worsening network: does not pile up frames", worsening.delay < 1)
    worsening.run(10); worsening.run(10); worsening.present("that got worse")
    check("worsening network: the quality goes down", worsening.average < 9_000_000 && worsening.delay < 0.3 && worsening.sent > 300)
    worsening.fits = 1e9; worsening.outbound = 0.002; worsening.run(40); worsening.run(5); worsening.present("that got better")
    check("improving network: the quality returns", worsening.average > 60_000_000)
    let calm = SimulatedNetwork(100e6, 0.03)
    calm.run(20); calm.run(5); let busy = calm.average; calm.present("outside, busy screen"); calm.run(20, full: 0.01); calm.run(5, full: 0.01); calm.present("outside, calm screen")
    check("outside, with a calm screen, rests at a lower quality", calm.average < busy * 85 / 100 && calm.average >= 6_000_000)
    let changes = SimulatedNetwork(100e6, 0.02)
    changes.run(10); changes.stalled = true; changes.run(2); changes.run(4); let stopped = changes.sent
    changes.run(4); let cameBack = changes.sent; changes.stalled = false; changes.run(10); changes.present("that stalled")
    check("stalled network: stops sending", stopped == 0)
    check("no answer for 8 s, tries again", cameBack > 0)
    check("and the picture returns", changes.sent > 500)
}

/// If a test was requested on the command line, runs it and exits. Otherwise, the test copy opens as the app.
func runTests() {
    // CommandRemote hang <folder>: a file that never opens must not stop the caller
    if let i = CommandLine.arguments.firstIndex(of: "hang") {
        let folder = CommandLine.arguments[i + 1], queue = DispatchQueue(label: "test"), pending = DispatchSemaphore(value: 0)
        var left: [UInt8] = [], bytes = 0, offered: UInt32 = 0
        let t = FileTransfers { kind, d in queue.async { left.append(kind); if kind == Msg.fileDataMac { bytes += d.count - 4 }; if kind == Msg.fileOffer { offered = (try! JSONDecoder().decode(FileList.self, from: d)).id }; if kind == Msg.fileOffer || kind == Msg.fileEndMac { pending.signal() } } }
        func ask(_ name: String) -> DispatchTimeoutResult {
            t.offer([URL(fileURLWithPath: folder + "/" + name)]); _ = pending.wait(timeout: .now() + 3)
            if name == "stuck.txt" { unlink(folder + "/" + name); mkfifo(folder + "/" + name, 0o600) } // opening it for reading waits forever
            var d = Data(); d.appendBE(offered); t.handle(Msg.fileRequest, d)
            return pending.wait(timeout: .now() + 2)
        }
        print("normal file:", ask("good.txt") == .success, "bytes", bytes)
        let before = Date(); let stuck = ask("stuck.txt") == .timedOut
        var free = false; queue.sync { free = true }
        let fast = Date().timeIntervalSince(before) < 6
        print("stuck file:", stuck, "main queue free:", free, "timeout", fast)
        exit(bytes > 0 && stuck && free && fast ? 0 : 1)
    }
    // CommandRemote screens <folder>: draws the settings window into files, without showing anything
    if let i = CommandLine.arguments.firstIndex(of: "screens") {
        let folder = CommandLine.arguments[i + 1], s = Status(.unattended)
        let (j, c) = SettingsWindow.build(s)
        for (name, e) in [("on", AppState.ready), ("off", .off)] {
            let m = MacMenu(); m.permitted = { true }; m.enabled = e != .off; m.state = e
            let w = NSWindow(contentRect: m.header.frame, styleMask: [.borderless], backing: .buffered, defer: false), v = m.header
            w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = .darkGray; w.contentView = v
            RunLoop.main.run(until: Date() + 0.5); v.layoutSubtreeIfNeeded()
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
            try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/menu-\(name).png"))
        }
        for dark in [true, false] {
            j.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for a in SettingsWindow.Tab.allCases {
                c.selectedTabViewItemIndex = a.rawValue
                RunLoop.main.run(until: Date() + 1.2)
                let v = j.contentView!.superview!; v.layoutSubtreeIfNeeded()
                let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
                try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(Language.system)-\(a)-\(dark ? "dark" : "light").png"))
                print(a, dark, v.bounds.size)
            }
        }
        exit(0)
    }
    // CommandRemote units: what needs neither screen nor network
    if CommandLine.arguments.contains("units") {
        var failedChecks = 0
        func check(_ name: String, _ ok: Bool) { if !ok { failedChecks += 1; print("FAIL", name) } }
        check("account ignores upper and lower case", sameAccount(" Ana.Silva ", "ana.silva") && !sameAccount("ana.silv", "ana.silva") && !sameAccount("", "ana.silva"))
        check("log entry on one line", singleLine("a\nb\r\u{2028}c\u{1b}é") == "a b  c é")
        let reg = FileManager.default.temporaryDirectory.appendingPathComponent("command-remote-test-log-\(getpid())")
        let full = (1...1000).map { "line \($0)\n" }.joined()
        try! full.write(to: reg, atomically: true, encoding: .utf8)
        LaunchService.trimLog(reg, maximum: 100_000, keeps: 100); check("a small log does not change", (try? String(contentsOf: reg, encoding: .utf8)) == full)
        let openFile = open(reg.path, O_WRONLY | O_APPEND) // as launchd leaves it
        LaunchService.trimLog(reg, maximum: 5000, keeps: 100); write(openFile, "after\n", 7); close(openFile)
        let remained = ((try? String(contentsOf: reg, encoding: .utf8)) ?? "").split(separator: "\n")
        check("a large log keeps only the end, in whole lines", remained.count < 12 && remained.first?.hasPrefix("line 99") == true && remained.suffix(2) == ["line 1000", "after"])
        try? FileManager.default.removeItem(at: reg)
        LockMarker.clear(); check("no marker", !LockMarker.exists)
        LockMarker.setMark(); check("with marker", LockMarker.exists)
        LockMarker.clear(); check("marker cleared", !LockMarker.exists)
        try! "another boot of the Mac".write(to: LockMarker.location, atomically: true, encoding: .utf8)
        check("marker from before the restart", !LockMarker.exists)
        check("old marker goes away", !FileManager.default.fileExists(atPath: LockMarker.location.path))
        // Names in the keychain and on the network. Installed versions depend on them: if one of these fails, undo the rename.
        func names<T: Encodable>(_ v: T) -> [String] { ((try? JSONSerialization.jsonObject(with: JSONEncoder().encode(v))) as? [String: Any])?.keys.sorted() ?? [] }
        check("stored identity keeps its names", names(Identity.Stored(certificate: Data(), key: Data())) == ["certificado", "chave"])
        check("file item keeps its names", names(FileItem(name: "a", size: 1, folder: false)) == ["nome", "pasta", "tam"])
        check("file list keeps its names", names(FileList(id: 1, items: [], picture: true, continues: true)) == ["id", "imagem", "itens", "segue"])
        check("old protocol", ProtocolVersion.of([:]) == 1 && ProtocolVersion.of(["protocolo": "x"]) == 1)
        check("new protocol", ProtocolVersion.of(["protocolo": "7"]) == 7)
        // The same certificate must give the same code on Windows: see tests/CodeTests.cs.
        check("code", Identity.code(of: Data("abc".utf8)) == "RBW3-FHWH-299Y-NJC3")
        func ip(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> Bool { isPrivateNetwork(a << 24 | b << 16 | c << 8 | d) }
        check("private networks", ip(10, 0, 0, 1) && ip(172, 16, 0, 1) && ip(172, 31, 9, 9) && ip(192, 168, 1, 1) && ip(100, 64, 0, 1) && ip(100, 127, 0, 1) && ip(127, 0, 0, 1))
        check("internet", !ip(8, 8, 8, 8) && !ip(172, 32, 0, 1) && !ip(100, 128, 0, 1) && !ip(192, 169, 0, 1))
        let m = MacMenu(); var allowed = true
        m.permitted = { allowed }
        func statusText(_ e: AppState) -> String { m.state = e; m.menuNeedsUpdate(m.menu); return m.header.statusText.stringValue }
        check("menu ready", statusText(.ready) == Language.menu("Ready to connect") && m.header.key.isOn)
        allowed = false; check("menu without permission", statusText(.ready) == Language.menu("Permissions still needed"))
        check("menu connected", statusText(.connected) == Language.menu("Connected"))
        check("menu without network", statusText(.noNetwork) == Language.menu("No network"))
        check("menu waiting", statusText(.keys) == Language.menu("Waiting for the Mac to unlock its keys..."))
        m.enabled = false; check("menu off", statusText(.off) == Language.menu("Remote access is off") && !m.header.key.isOn)
        var asked: Bool?; m.onSwitch = { asked = $0 }; m.header.key.performClick(nil); check("menu switch", asked == true)
        check("menu bar icons", [AppState.ready, .connected, .off].allSatisfy { NSImage(systemSymbolName: App.symbol($0), accessibilityDescription: nil) != nil })
        check("menu shortcuts", m.menu.items.filter { !$0.keyEquivalent.isEmpty }.map { $0.keyEquivalent } == [",", "q"] && m.menu.items.allSatisfy { $0.keyEquivalent.isEmpty || $0.keyEquivalentModifierMask == .command })
        check("window shortcuts", windowShortcuts().items[0].submenu!.items.map(\.keyEquivalent) == ["c", "w"])
        check("dock", Dock.policy(welcome: false, hidden: true) == .accessory && Dock.policy(welcome: true, hidden: true) == .regular && Dock.policy(welcome: false, hidden: false) == .regular)
        check("language", Language.preferred(["pt-BR", "en"]) == "pt" && Language.preferred(["fr-FR", "es-419", "en"]) == "es" && Language.preferred(["en-US"]) == "en" && Language.preferred(["fr-FR"]) == "en" && Language.preferred([]) == "en")
        for t in ["Connection", "Settings", "About", "Permissions", "Window", "Hide Dock icon", "The app stays in the menu bar only.", "Already turned on the screen switch? macOS only confirms it after the app reopens.", "With nobody nearby", "Language", "Follows the Mac's language.", "Change", "Show the log in Finder", "What the app wrote down, to track down problems.", "Allow connections", "Remote access is off", "Remote access was turned off on this Mac.", "Turn off remote access?", "Someone is connected. The session will end, and access can only be turned on again at this Mac.", "Turn Off", "Close", "Version", "Permissions still needed", "Ready to connect", "Quit and lose access to this Mac?", "The connection drops right away, and nobody can get in remotely until someone opens the app at this Mac. To just end the session, close the window on Windows.", "Quit Anyway"] { check("translation of \(t)", Language.texts[t] != nil) }
        testPacing(check)
        testLimit(check)
        testSendQueue(check)
        testCleanup(check)
        testSpot(check)
        print("units tested, failures: \(failedChecks)")
        exit(failedChecks == 0 ? 0 : 1)
    }
    // CommandRemote letters: types everything into its own text field, without touching the system's keyboard
    if CommandLine.arguments.contains("letters") {
        let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = v; v.isRichText = false; v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false
        let e = Input()
        e.letters = Letters(keyboardKind: e.keyboardKind)
        // Plain letter: what the event carries. Accent + letter: what the macOS text field puts together.
        var events: [NSEvent] = []
        e.offset = { c in if c.type == .keyDown, let n = NSEvent(cgEvent: c) { events.append(n) } }
        var failedChecks = 0
        e.locked = { false }
        for shift in [false, true] {
            if shift { e.keyCode(56, true) } // with the Windows Shift pressed it must give the same
            for l in (32...126).map { UInt16($0) } + Array("áéíóúàâêôãõçñüÁÉÍÓÚÀÂÊÔÃÕÇÑÜ€£ß".utf16) {
                v.string = ""; events = []
                e.letter(44, [l]); e.windowsKey(44, false)
                if events.count == 1 { v.string = events[0].characters ?? "" } else { events.forEach { v.keyDown(with: $0) } }
                let wants = String(utf16CodeUnits: [l], count: 1)
                if v.string != wants { failedChecks += 1; print("FAIL shift=\(shift) wants [\(wants)] got [\(v.string)]") }
            }
        }
        // A Globe (fn) key stuck on the Mac must not go along: Globe + A goes to the Dock. The arrows carry this mark built in.
        e.windowsKey(56, false)
        var flagsIn: [CGEventFlags] = []
        e.offset = { c in flagsIn.append(c.flags) }
        e.keyCode(123, true); e.keyCode(123, false)
        if !flagsIn.allSatisfy({ $0.contains(.maskSecondaryFn) }) { failedChecks += 1; print("FAIL arrow without its flag") }
        flagsIn = []
        e.letter(0, [97]); e.windowsKey(0, false); e.letter(0, [65]); e.windowsKey(0, false)
        e.keyCode(36, true); e.keyCode(36, false); e.moveTo(9, 9); e.wheel(0, 1)
        if flagsIn.contains(where: { $0.contains(.maskSecondaryFn) }) { failedChecks += 1; print("FAIL the Globe key went along") }
        if flagsIn.last!.rawValue & Input.sides.values.reduce(0, |) != 0 { failedChecks += 1; print("FAIL a stuck modifier went along") }
        e.offset = { c in if c.type == .keyDown, let n = NSEvent(cgEvent: c) { events.append(n) } }
        print("letters tested, failures: \(failedChecks)")
        // As on the locked screen: a held and repeated Shift must not show up, and the password must come out whole.
        e.windowsKey(56, false)
        var kinds: [CGEventType] = []; var text = ""
        e.offset = { c in kinds.append(c.type); if c.type == .keyDown, let n = NSEvent(cgEvent: c) { text += n.characters ?? "" ; if !n.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty { failedChecks += 1; print("FAIL modifier") } } }
        e.locked = { true }
        let password = "Ab/;[]'\"?~^c@9ã"
        e.loginPassword = Array(password.utf16)
        for _ in 0..<8 { e.windowsKey(56, true) }
        for l in password.utf16 { e.letter(44, [l]); e.windowsKey(44, false) }
        e.windowsKey(56, false)
        if text != password || kinds.contains(.flagsChanged) { failedChecks += 1; print("FAIL locked [\(text)]") }
        e.windowsKey(36, true); e.windowsKey(36, false)
        text = ""; kinds = []
        /// Waits for it to happen, and not for a fixed time: on a slow machine a fixed one ends too soon.
        func waitFor(_ s: Double, _ upTo: () -> Bool) { let end = Date() + s; while !upTo() && Date() < end { RunLoop.main.run(until: Date() + 0.05) } }
        var finished = false
        e.unlock(.main, { true }) { finished = true }
        e.letter(44, [120]) // what the person types meanwhile must not get mixed in
        waitFor(60) { finished }
        if !finished { failedChecks += 1; print("FAIL automatic did not finish") }
        let got = text.filter({ $0 != "\u{7F}" }), didBlackOut = text.components(separatedBy: "\r").dropFirst().first?.prefix(while: { $0 == "\u{7F}" }).count ?? 0
        if got != password + "\r" + password + "\r" || didBlackOut <= password.utf16.count || kinds.contains(.flagsChanged) { failedChecks += 1; print("FAIL automatic \(text.debugDescription)") }
        // Unlocked at the first try: it must not type again on the open desktop.
        text = ""; var enters = 0, ends = 0
        let previous = e.offset!
        e.offset = { c in previous(c); if c.type == .keyDown, c.getIntegerValueField(.keyboardEventKeycode) == 36 { enters += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { e.locked = { false } } } }
        let t0 = Date(); var took = 0.0
        e.unlock(.main, { true }) { ends += 1; took = Date().timeIntervalSince(t0) }
        waitFor(30) { ends > 0 }
        RunLoop.main.run(until: Date() + 1) // and nothing else may come afterwards
        if enters != 1 || ends != 1 || text.filter({ $0 != "\u{7F}" }) != password + "\r" { failedChecks += 1; print("FAIL fast enters=\(enters) ends=\(ends)") }
        print("fast: \(Int(took * 1000))ms")
        print("locked screen tested, failures: \(failedChecks)")
        exit(failedChecks == 0 ? 0 : 1)
    }
}
#endif
