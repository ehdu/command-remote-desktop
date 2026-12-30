// Whoever serves Windows: connection, sign-in, session, screen and clipboard.
import AppKit
import Carbon
import IOKit.pwr_mgt
import Network
import OpenDirectory
import ScreenCaptureKit

final class MacServer {
    private let queue = DispatchQueue(label: "command-remote", qos: .userInteractive)
    private lazy var video = Video(queue: queue)
    private let input = Input()
    // A large copy that stayed on Windows: it only comes when pasted. The "Paste" of a menu is held until it arrives.
    private var pending = -1 // changeCount of the placeholder on the clipboard
    private var heldPaste: CGPoint?
    private var contextMenuPoint: CGPoint? // where the menu was opened; empty = menu at the top
    private var heldMenu: CGPoint?
    private var under: PasteMenu.Spot?

    private func markPending() {
        heldPaste = nil
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.command-remote-desktop/espera", isDirectory: true)
        // If a program pastes some other way, this note comes out, and not the Mac's old copy.
        let u = folder.appendingPathComponent(Language.notice("The copy is still on Windows") + ".txt")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Language.notice("To bring the files, paste again with Ctrl+V.").write(to: u, atomically: true, encoding: .utf8)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([u as NSURL])
        clipboardCount = NSPasteboard.general.changeCount
        pending = clipboardCount
    }

    private func click(_ b: UInt8, _ pressed: Bool) {
        if pressed {
            if b == 0, pending == NSPasteboard.general.changeCount, PasteMenu.isUnder(input.pointer) {
                // Closes the menu now, as in a normal click. When the copy arrives, it is opened and clicked again at the same spot.
                heldPaste = input.pointer; heldMenu = contextMenuPoint
                input.tap(53) // Esc
                let location = heldMenu, c = client
                func look(_ tries: Int) { // the menu fades out
                    queue.asyncAfter(deadline: .now() + (tries == 0 ? 0.35 : 0.1)) { [self] in
                        guard c === client, heldPaste != nil else { return }
                        under = location.flatMap { PasteMenu.spot($0) }
                        if under?.isMenu == true && tries < 5 { look(tries + 1) } else { send(Msg.pasteMenu, Data()) }
                    }
                }
                look(0)
                return
            }
            // The right button, or Control + click, opens the menu there. Any other click is the Edit menu, at the top.
            if b == 1 { contextMenuPoint = input.pointer } else if b == 0 { contextMenuPoint = nil }
        }
        input.button(b, pressed) // releasing a button that was not pressed does nothing
    }

    /// The copy arrived: paste where the person had asked.
    private func releasePaste(_ tries: Int = 0) {
        guard let p = heldPaste, let c = client else { return }
        func after(_ s: Double, _ f: @escaping () -> Void) { queue.asyncAfter(deadline: .now() + s) { [self] in if c === client, heldPaste == p { f() } } }
        // Something is being dragged: wait for the release.
        if input.anyPressed { if tries < 50 { after(0.1) { [self] in releasePaste(tries + 1) } } else { giveUpOnMenu("mouse pressed") }; return }
        guard let r = heldMenu else { heldPaste = nil; input.paste(); log("pasted with the keyboard"); return } // Edit menu: same as Command+V
        // The window changed while the copy was coming: do not paste in the wrong place.
        let nowTime = PasteMenu.spot(r)
        guard let before = under, let nowTime, PasteMenu.same(before, nowTime) else { giveUpOnMenu("the spot changed: \(under?.role ?? "nothing") -> \(nowTime?.role ?? "nothing"), same window: \(under?.window == nowTime?.window)"); return }
        let back = input.pointer
        input.goBack(a: r); input.button(1, true); input.button(1, false)
        func find(_ n: Int) {
            after(0.08) { [self] in
                if n == 1 { input.goBack(a: p) }
                guard n > 1, PasteMenu.isUnder(p) else {
                    if n < 12 { find(n + 1) } else { input.tap(53); input.goBack(a: back); giveUpOnMenu("the menu did not open the same way") }
                    return
                }
                input.button(0, true); input.button(0, false)
                heldPaste = nil
                input.goBack(a: back)
                log("pasted from the menu")
            }
        }
        find(0)
    }

    private func giveUpOnMenu(_ reason: String) {
        heldPaste = nil
        log("did not paste from the menu: \(reason)")
        send(Msg.fileError, Data(Language.notice("The copy reached the Mac. Now just paste again.").utf8))
    }
    private lazy var files = FileTransfers { [unowned self] t, d in queue.async { self.sendFile(t, d) } }
    private var listener: NWListener?
    private var currentIP: String?, identity: sec_identity_t?
    private var client: NWConnection?
    private let pacing = Pacing()
    private var virtualScreen: VirtualDisplay?, screenExitId = 0
    private var backdrop: Data?
    private var screenReady = false, changedAt = 0.0, screenNoticeId = 0, resumes = 0, resuming = false, monitors: [CGDirectDisplayID] = []
    private var wantsClipboard = true, wantsLock = false, wantsBlackout = false, blackedOut = false, leftOnPurpose = false
    private var grace = DROP_GRACE // seconds to come back after a drop; 0 = lock at once
    private var silence = 0 // seconds without hearing from Windows, which gives a sign every second
    private var paused = false // the window on Windows is minimized: sound and connection go on, pictures do not
    // Pictures wait here, and not inside the connection: that way sound, cursor and replies go ahead of them.
    private var output = SendQueue(), sendingNow = false
    private var lastCursor = Data()
    private var failures: [String: [Date]] = [:], signedInBefore: Set<String> = []
    private var timers: [DispatchSourceTimer] = []
    private var clipboardCount = 0
    private var power: IOPMAssertionID = 0
    private var activity: NSObjectProtocol?
    private var lockingFirst = false // the app crashed in the middle of a session: lock the Mac before serving anyone
    private var allowing = true // the menu's switch
    var onChange: (AppState) -> Void = { _ in }

    private func every(_ s: Double, _ f: @escaping () -> Void) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + s, repeating: s)
        t.setEventHandler(handler: f)
        t.resume()
        timers.append(t)
    }

    /// Reads the Mac's keyboard layout (on the main thread) and hands it to the queue that handles the keys.
    func readLayout() {
        let l = Letters(keyboardKind: input.keyboardKind)
        queue.async { self.input.letters = l }
    }

    func start() {
        // The port first: nothing that comes later may delay or prevent access.
        queue.async { [self] in
            video.canSend = { [unowned self] in
                guard client != nil, !paused else { return false }
                return pacing.canSend(waitingToLeave: output.hasImage)
            }
            video.onCompressed = { [unowned self] key, payload in
                pacing.left(payload.count)
                sendImage(Msg.frame, Data([key ? 1 : 0]) + payload)
            }
            video.onGiveUp = { [unowned self] in pacing.gaveUp() }
            video.onAudio = { [unowned self] d in send(Msg.sound, d) }
            files.onPlace = { [unowned self] urls, id in
                queue.async { [self] in // on the same queue as the one watching for copies, so as not to offer it back to Windows
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects(urls)
                    clipboardCount = NSPasteboard.general.changeCount
                    send(Msg.fileReady, id)
                    releasePaste()
                }
            }
            files.onPlaceImage = { [unowned self] png, id in
                let tiff = ClipboardImages.tiff(png)
                queue.async { [self] in
                    ClipboardImages.place(png, tiff, on: .general)
                    clipboardCount = NSPasteboard.general.changeCount
                    log("picture received: \(png.count / 1024) kB")
                    send(Msg.fileReady, id)
                    releasePaste()
                }
            }
            video.onScreenChanged = { [unowned self] w, h in
                pacing.empty()
                var d = Data(); d.appendBE(UInt32(w)); d.appendBE(UInt32(h))
                sendImage(Msg.screen, d) // on the same queue: never gets ahead of a frame of the previous screen
            }
            video.onFailure = { [unowned self] reason in
                log(reason)
                if let c = client { refuse(c, reason) }
            }
            if LockMarker.exists {
                lockingFirst = true
                Privacy.lock(queue) { [self] ok in
                    log("the app closed in the middle of a session: mac locked: \(ok ? "yes" : "no")")
                    if ok { LockMarker.clear() } else { keepTrying(screenExitId) {} }
                    lockingFirst = false
                    openPort()
                }
            }
            openPort()
            every(5) { [unowned self] in openPort() }
            every(0.25) { [unowned self] in adjustQuality() }
            every(5) { [unowned self] in if client != nil, let r = video.summary() { log("5s: \(r) \(pacing.summary())") } }
            every(1.0 / 30) { [unowned self] in checkCursor() }
            every(0.4) { [unowned self] in checkClipboard() }
            every(1) { [unowned self] in keepBlackedOut(); verifyDesktop(); watchSilence() }
            every(600) { [unowned self] in files.clear() }
            #if !TESTING
            every(600) { LaunchService.trimLog() }
            #endif
        }
        CGDisplayRegisterReconfigurationCallback({ _, _, me in
            Unmanaged<MacServer>.fromOpaque(me!).takeUnretainedValue().screensChanged()
        }, Unmanaged.passUnretained(self).toOpaque())
        readLayout()
        DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in self?.readLayout() }
        Backdrop.wallpaper { [self] d in queue.async { if self.backdrop == nil { self.backdrop = d } } }
    }

    /// Serves on every network of this Mac, always with TLS and its identity. `receive` decides who may talk to it.
    private func openPort() {
        if lockingFirst { return }
        if identity == nil { onChange(.keys); identity = Identity.open() } // macOS may ask on the screen and stop here until someone answers
        guard let identity else { return }
        guard allowing else { onChange(.off); return }
        let ip = ipTailscale() ?? ipLocal()
        if listener != nil {
            if ip != currentIP { currentIP = ip; if client == nil { reportReady() } }
            return
        }
        currentIP = ip
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 3
        tcp.keepaliveCount = 3
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_tls_resumption_enabled(tls.securityProtocolOptions, false)
        let p = NWParameters(tls: tls, tcp: tcp)
        p.allowLocalEndpointReuse = true
        #if TESTING // accepts any password: must never be visible from outside
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: PORT)!)
        let created = try? NWListener(using: p)
        #else
        let created = try? NWListener(using: p, on: NWEndpoint.Port(rawValue: PORT)!)
        #endif
        guard let l = created else { return }
        l.stateUpdateHandler = { [weak self, weak l] state in
            guard let self, let l, l === self.listener else { return }
            switch state {
            case .ready: log("listening on \(PORT)"); self.reportReady()
            case .failed(let e): log("port: \(e)"); l.cancel(); self.listener = nil
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.receive(c) }
        listener = l
        l.start(queue: queue)
    }
    private func reportReady() { onChange(!allowing ? .off : currentIP == nil ? .noNetwork : .ready) }

    /// When off, the port closes and whoever was connected leaves knowing why. The Mac locks at once, if the session asked for it.
    func allow(_ yes: Bool) {
        queue.async { [self] in
            guard yes != allowing else { return }
            allowing = yes
            log("remote access \(yes ? "on" : "off")")
            if yes { openPort(); return }
            listener?.cancel(); listener = nil
            if let c = client { leftOnPurpose = true; endSession(c); refuse(c, Language.notice("Remote access was turned off on this Mac.")) }
            reportReady()
        }
    }

    private func receive(_ c: NWConnection) {
        guard isPrivateNetwork(c.endpoint) else { log("refused, came from the internet"); c.cancel(); return }
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c else { return }
            switch state {
            case .failed, .cancelled: self.endSession(c)
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 15) { [weak self, weak c] in
            if let self, let c, c !== self.client { c.cancel() }
        }
        read(c)
    }

    private func read(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 5, maximumLength: 5) { [weak self] header, _, _, failure in
            guard let self, let header, header.count == 5, failure == nil else { c.cancel(); return }
            let kind = header[header.startIndex], n = Int(header.u32(1))
            // Before the sign-in, only a small message is accepted.
            guard n <= (c === self.client ? 8_000_000 : 4096) else { c.cancel(); return }
            if n == 0 { self.handle(c, kind, Data()); self.read(c); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, failure in
                guard let d, d.count == n, failure == nil else { c.cancel(); return }
                self.handle(c, kind, d)
                self.read(c)
            }
        }
    }

    private func handle(_ c: NWConnection, _ kind: UInt8, _ d: Data) {
        if kind == Msg.signIn { if c !== client { login(c, d) }; return }
        guard c === client else { c.cancel(); return }
        silence = 0
        switch kind {
        case Msg.moveTo where d.count == 4: input.moveTo(d.u16(0), d.u16(2))
        case Msg.button where d.count == 6:
            input.moveTo(d.u16(2), d.u16(4))
            click(d[d.startIndex], d[d.startIndex + 1] == 1)
        case Msg.wheel where d.count == 4: input.wheel(d.i16(0), d.i16(2))
        case Msg.keyCode where d.count == 3: input.windowsKey(d.u16(0), d[d.startIndex + 2] == 1)
        case Msg.letter where d.count >= 4 && d.count <= 12 && d.count % 2 == 0:
            input.letter(d.u16(0), stride(from: 2, to: d.count, by: 2).map { d.u16($0) })
        case Msg.text:
            if let t = String(data: d, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t, forType: .string)
                clipboardCount = NSPasteboard.general.changeCount
            }
        case Msg.requestKeyframe: video.keyframe()
        case Msg.pause where d.count == 1:
            paused = d[d.startIndex] == 1
            log(paused ? "picture paused" : "picture back")
            if !paused { pacing.resume(); video.keyframe() }
        case Msg.quit: leftOnPurpose = true; c.cancel(); endSession(c)
        case Msg.ping: send(Msg.pong, d)
        case Msg.fileStart...Msg.fileCancel:
            if kind == Msg.fileCancel { heldPaste = nil }
            files.handle(kind, d)
        case Msg.copyPending: markPending()
        case Msg.received:
            pacing.confirmed()
        case Msg.quality where d.count == 2: video.setLimit(Int(d.u16(0))); log("quality \(d.u16(0))M")
        default: break
        }
    }

    private func login(_ c: NWConnection, _ d: Data) {
        // By origin: whoever mistypes the password on another computer does not lock the owner out.
        var origin = "?"
        if case .hostPort(let h, _) = c.endpoint { origin = "\(h)" }
        for (k, v) in failures { let r = v.filter { $0.timeIntervalSinceNow > -300 }; failures[k] = r.isEmpty ? nil : r }
        let j = try? JSONSerialization.jsonObject(with: d) as? [String: String]
        // Only becomes the language of the notices after signing in: a stranger does not change that of whoever is connected.
        let lang = Language.choose(j?["idioma"] ?? "en")
        func notice(_ t: String) -> String { Language.translate(t, lang) }
        guard failures[origin, default: []].count < 5, signedInBefore.contains(origin) || failures.values.reduce(0, { $0 + $1.count }) < 40 else { refuse(c, notice("Too many attempts. Wait 5 minutes.")); return }
        guard let j, let user = j["usuario"], let password = j["senha"] else { c.cancel(); return }
        let protocolNumber = ProtocolVersion.of(j)
        guard protocolNumber >= ProtocolVersion.minimum else { refuse(c, notice("The app on this computer is too old for this Mac. Update it.")); return }
        guard !user.trimmingCharacters(in: .whitespaces).contains(" ") else { refuse(c, notice("Use the account's short name, without spaces: it is the name of your home folder on the Mac.")); return }
        // Still a stranger: only letters, numbers and dots, so they cannot write whatever they want in the log.
        log("windows: version \((j["versao"] ?? "old").filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }.prefix(20)) protocol \(protocolNumber)")
        failures[origin, default: []].append(Date()) // counts as a failure already, so simultaneous attempts do not get around the limit
        DispatchQueue.global().async {
            #if TESTING
            var ok = true
            #else
            var ok = false
            #endif
            if sameAccount(user), !password.isEmpty,
               let no = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication)),
               let reg = try? no.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil) {
                ok = (try? reg.verifyPassword(password)) != nil
            }
            self.queue.async {
                guard ok else { log("sign-in refused from \(c.endpoint)"); self.refuse(c, notice("Wrong user name or password.")); return }
                self.failures[origin] = nil; self.signedInBefore.insert(origin)
                self.video.withSound = j["som"] != "0"
                self.accept(c, Int(j["maxMbps"] ?? "") ?? 80, j["tela"] ?? "", lang: lang, lock: j["bloquear"] == "1", grace: j["tolerancia"].flatMap { Double($0) }.map { min(max($0, 0), 300) } ?? DROP_GRACE)
                if c === self.client {
                    self.wantsClipboard = j["copiar"] != "0"
                    self.wantsBlackout = j["apagar"] == "1"
                    if self.blackedOut && !self.wantsBlackout { self.restoreMonitor() }
                    self.keepBlackedOut()
                }
                guard c === self.client else { return }
                self.input.releaseGlobe()
                self.input.loginPassword = Array(password.utf16)
                #if !TESTING // the test never types on the real password screen
                if self.input.locked() { self.video.hiding = true; self.signInAutomatically(c, 0) }
                #endif
            }
        }
    }

    /// Waits for the virtual screen to take over (a screen change would clear the field halfway) and for the monitor to wake; then types and shows the Mac already open.
    private func signInAutomatically(_ c: NWConnection, _ tries: Int) {
        guard c === client else { return }
        let ready = screenReady && !resuming && !video.holding && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        if !ready && tries < 40 { queue.asyncAfter(deadline: .now() + 0.1) { self.signInAutomatically(c, tries + 1) }; return }
        queue.asyncAfter(deadline: .now() + 0.25) {
            self.input.unlock(self.queue, { c === self.client }) {
                // A moment for the entry animation to end. If it failed, show the password screen so the person can type.
                self.queue.asyncAfter(deadline: .now() + 0.35) { if c === self.client { self.video.hiding = false } }
            }
        }
    }

    private func refuse(_ c: NWConnection, _ reason: String) {
        c.send(content: packet(Msg.reply, Data([0]) + Data(reason.utf8)), completion: .contentProcessed { _ in c.cancel() })
    }

    private func accept(_ c: NWConnection, _ maxMbps: Int, _ screen: String, lang: String, lock: Bool, grace: Double) {
        guard c.state == .ready else { return }
        guard allowing else { refuse(c, Language.translate("Remote access was turned off on this Mac.", lang)); return }
        #if !TESTING
        guard CGPreflightScreenCaptureAccess() else { refuse(c, Language.translate("Allow Screen Recording for Command Remote Desktop in the Mac's System Settings.", lang)); return }
        #endif
        if let legacy = client { endSession(legacy, switching: true); refuse(legacy, Language.notice("Another computer connected to this Mac.")) }
        client = c; Language.client = lang
        // Before anything else: if the app crashes right at the start, whoever opens next knows it must lock.
        wantsLock = lock; self.grace = grace; silence = 0
        if lock { LockMarker.setMark() } else { LockMarker.clear() }
        video.hiding = false; video.holding = false; video.rightScreen = nil
        leftOnPurpose = false
        heldPaste = nil
        lastCursor = Data()
        clipboardCount = NSPasteboard.general.changeCount
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Command Remote Desktop connected" as CFString, &power)
        var id: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Command Remote Desktop" as CFString, kIOPMUserActiveLocal, &id)
        send(Msg.reply, Data([1]) + Data((AXIsProcessTrusted() ? "" : Language.notice("Allow Accessibility to use the mouse and keyboard.")).utf8))
        send(Msg.version, (try? JSONEncoder().encode(["protocolo": "\(ProtocolVersion.current)", "versao": APP_VERSION])) ?? Data()) // an old Windows app ignores it
        if let backdrop { send(Msg.backdrop, backdrop) }
        // Without this macOS slows the app down, for being in the background (App Nap).
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Command Remote Desktop connected")
        log("connected: \(c.endpoint)")
        onChange(.connected)
        video.setLimit(maxMbps, begin: true)
        paused = false; output = SendQueue(); sendingNow = false
        pacing.restart()
        prepareScreen(screen)
    }

    /// `request` = "3440x1440" for a virtual screen of that size, or empty for the Mac's own screen.
    private func prepareScreen(_ request: String) {
        screenExitId += 1
        screenReady = false
        #if TESTING
        screenReady = true
        let p = request.split(separator: "x").compactMap { Int($0) }
        video.startTest(p.count == 2 ? p[0] : 1920, p.count == 2 ? p[1] : 1080)
        #else
        let doubled = request.hasSuffix("@2")
        let p = request.replacingOccurrences(of: "@2", with: "").split(separator: "x").compactMap { UInt32($0) }
        let wants = p.count == 2 && (800...5120).contains(p[0]) && (600...2880).contains(p[1]) ? (p[0] & ~1, p[1] & ~1) : nil
        if wants == nil && virtualScreen == nil || virtualScreen != nil && wants != nil && virtualScreen!.width == wants!.0 && virtualScreen!.height == wants!.1 && virtualScreen!.doubled == doubled {
            screenReady = true
            video.start()
            return
        }
        virtualScreen = nil
        let s = screenExitId
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let t = wants.flatMap { VirtualDisplay.create(width: $0.0, height: $0.1, doubled: doubled) }
            func followUp(_ tries: Int) {
                if let t, !t.ready, tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { followUp(tries + 1) }; return }
                let ok = t.map { $0.ready && $0.takeOverDesktop() } ?? false
                if wants != nil { log("virtual screen \(request): created=\(t != nil) tookOver=\(ok) refusals=\(t?.variant ?? 4) wait=\(tries * 100)ms") }
                self.queue.asyncAfter(deadline: .now() + 0.8) {
                    guard s == self.screenExitId, self.client != nil else { return }
                    self.virtualScreen = ok ? t : nil
                    self.screenReady = true
                    self.video.start()
                }
            }
            followUp(0)
        }
        #endif
    }

    /// The Mac is going to restart or shut down: tells whoever is connected, so the window closes instead of trying again.
    func sayGoodbye() {
        let went = DispatchSemaphore(value: 0)
        queue.async { [self] in
            guard let c = client else { went.signal(); return }
            log("goodbye: the Mac is going to shut down or restart")
            c.send(content: packet(Msg.reply, Data([0])), completion: .contentProcessed { _ in went.signal() })
        }
        if went.wait(timeout: .now() + 1.5) == .success { usleep(300_000) } // gives it time to leave through the network
    }

    /// The app is going to close with someone connected, or right after a drop: lock first, because without it nobody else will.
    func lockOnQuit() {
        let went = DispatchSemaphore(value: 0)
        queue.async { [self] in
            guard LockMarker.exists else { went.signal(); return }
            Privacy.lock(queue) { ok in
                log("mac locked on closing the app: \(ok ? "yes" : "no")")
                if ok { LockMarker.clear() }
                went.signal()
            }
        }
        _ = went.wait(timeout: .now() + 4)
    }

    /// The Wi-Fi dropped or the PC went to sleep: macOS would take some 15 seconds to notice by itself.
    private func watchSilence() {
        guard let c = client else { return }
        silence += 1
        if silence == 8 { log("Windows stopped responding"); c.cancel(); endSession(c) }
    }

    /// `switching`: another connection, maybe the same person coming back, takes over now. Locking here would shut the screen in their face.
    private func endSession(_ c: NWConnection, switching: Bool = false) {
        guard c === client else { return }
        client = nil
        if let u = video.toBackdrop { DispatchQueue.global(qos: .utility).async { if let d = Backdrop.blur(CIImage(cvPixelBuffer: u)) { self.queue.async { self.backdrop = d } } } }
        video.stopAll()
        files.stopAll()
        input.releaseAll()
        IOPMAssertionRelease(power)
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
        log("disconnected")
        // Closed the window: lock now. Drop: wait as long as the person chose, so whoever reconnects finds everything as it was.
        screenExitId += 1
        let s = screenExitId
        let alreadySaved = leftOnPurpose || grace == 0 && !switching
        func after(_ pending: Double, _ f: @escaping (MacServer) -> Void) {
            queue.asyncAfter(deadline: .now() + pending) { [weak self] in if let self, s == self.screenExitId, self.client == nil { f(self) } }
        }
        // If it locked on closing, it does not lock again: that would throw out whoever signed in later, through another program or sitting at the Mac.
        if alreadySaved { saveMac(s) { after(DROP_GRACE) { $0.virtualScreen = nil } } }
        else { after(switching ? DROP_GRACE : grace) { me in me.saveMac(s) { me.virtualScreen = nil } } }
        reportReady()
    }

    /// Locks first and only then gives the picture back to the monitor, so nothing shows on it in between.
    private func saveMac(_ s: Int, _ after: @escaping () -> Void) {
        guard wantsLock else { restoreMonitor(); after(); return }
        Privacy.lock(queue) { [weak self] ok in
            log("mac locked on disconnecting: \(ok ? "yes" : "no")")
            guard let self, s == self.screenExitId, self.client == nil else { return }
            guard ok else { self.keepTrying(s, after); return }
            LockMarker.clear()
            self.restoreMonitor()
            after()
        }
    }

    /// Did not lock: the monitor stays as it is (black, if the session asked) and it tries again until it works or someone connects.
    private func keepTrying(_ s: Int, _ after: @escaping () -> Void) {
        queue.asyncAfter(deadline: .now() + RETRY_DELAY) { [weak self] in
            guard let self, s == self.screenExitId, self.client == nil else { return }
            Privacy.lock(self.queue) { [weak self] ok in
                guard let self, s == self.screenExitId, self.client == nil else { return }
                guard ok else { self.keepTrying(s, after); return } // not logging every time: it can last for days
                log("mac locked after retrying: yes")
                LockMarker.clear()
                self.restoreMonitor()
                after()
            }
        }
    }

    private func restoreMonitor() {
        guard blackedOut else { return }
        blackedOut = false
        Privacy.lightUp()
        log("monitor lit")
    }

    /// macOS notifies before and after each change in the screens.
    func screensChanged() {
        queue.async { [self] in
            guard client != nil, virtualScreen != nil, !resuming else { return }
            if !video.holding { changedAt = ProcessInfo.processInfo.systemUptime }
            video.holding = true
            screenNoticeId += 1
            let a = screenNoticeId
            // The notifications come in bursts: act when they stop.
            queue.asyncAfter(deadline: .now() + 0.15) { if a == self.screenNoticeId { self.verifyDesktop() } }
        }
    }

    /// Turning the Mac's monitor on or off makes macOS put the desktop on it, and our screen becomes the second one, at another resolution.
    private func verifyDesktop() {
        guard client != nil, let t = virtualScreen else { video.holding = false; video.rightScreen = nil; return }
        guard !resuming else { return }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        let nowTime = ids.prefix(Int(n)).sorted()
        if nowTime != monitors { monitors = nowTime; resumes = 0; log("monitors on: \(nowTime.count) on the desktop: \(t.ownsDesktop)") }
        if t.ownsDesktop {
            video.rightScreen = t.displayID
            if video.holding { resumeImage("untouched") }
            return
        }
        // Gives up if macOS does not accept: better the wrong picture than a frozen one.
        guard resumes < 5 else {
            video.rightScreen = nil
            if video.holding { resumeImage("gave up") }
            return
        }
        if !video.holding { changedAt = ProcessInfo.processInfo.systemUptime; video.holding = true }
        resumes += 1; resuming = true
        let s = screenExitId
        DispatchQueue.main.async {
            let ok = t.takeOverDesktop()
            func look(_ tries: Int) {
                guard s == self.screenExitId, self.client != nil else { self.resuming = false; self.video.holding = false; return }
                if !t.ownsDesktop && tries < 30 { self.queue.asyncAfter(deadline: .now() + 0.05) { look(tries + 1) }; return }
                self.resuming = false
                if t.ownsDesktop { self.video.rightScreen = t.displayID; self.resumeImage("resumed") }
                else { log("desktop did not come back: accepted=\(ok) attempt=\(self.resumes)"); self.queue.asyncAfter(deadline: .now() + 0.3) { self.verifyDesktop() } }
            }
            self.queue.async { look(0) }
        }
    }

    private func resumeImage(_ how: String) {
        keepBlackedOut()
        video.holding = false
        video.start()
        log("desktop: \(how) in \(Int((ProcessInfo.processInfo.systemUptime - changedAt) * 1000))ms")
    }

    /// Repeats every second: changing resolution or waking the monitor undoes the black.
    private func keepBlackedOut() {
        guard wantsBlackout, client != nil || blackedOut else { return }
        let n = Privacy.blackOut(minus: virtualScreen?.displayID)
        if !blackedOut && n > 0 { blackedOut = true; log("monitor blacked out: \(n)") }
    }

    private func packet(_ kind: UInt8, _ d: Data) -> Data {
        var p = Data(capacity: d.count + 5)
        p.append(kind); p.appendBE(UInt32(d.count)); p.append(d)
        return p
    }

    private func send(_ kind: UInt8, _ d: Data) {
        guard let c = client else { return }
        c.send(content: packet(kind, d), completion: .contentProcessed { e in if e != nil { c.cancel() } })
    }

    private func sendImage(_ kind: UInt8, _ d: Data) {
        guard client != nil else { return }
        output.picture(packet(kind, d))
        drain()
    }
    /// Only the content waits its turn, with the end and the error that come after it: Windows counts on that order. Copy notice and confirmation go straight through.
    private func sendFile(_ kind: UInt8, _ d: Data) {
        guard [Msg.fileDataMac, Msg.fileEndMac, Msg.fileError].contains(kind) else { send(kind, d); return }
        guard client != nil else { return }
        output.file(packet(kind, d))
        drain()
    }
    private func drain() {
        guard !sendingNow, let c = client, let p = output.take() else { return }
        sendingNow = true
        c.send(content: p, completion: .contentProcessed { [weak self, weak c] e in
            guard let self, let c else { return }
            if e != nil { c.cancel(); return }
            guard c === self.client else { return }
            self.sendingNow = false
            self.drain()
        })
    }

    /// Is anyone connected now? The caller is the menu, on the main thread.

    private func adjustQuality() {
        guard client != nil, let created = pacing.adjust(bitrate: video.bitrate, limit: video.limit) else { return }
        video.setBitrate(created)
    }

    /// Sends the cursor's picture when it changes: [point x][point y] (2 bytes each) + PNG.
    private func checkCursor() {
        guard client != nil else { return }
        DispatchQueue.main.async {
            guard let c = NSCursor.currentSystem else { return }
            let w = Int(c.image.size.width), h = Int(c.image.size.height)
            guard w > 0, h > 0, w <= 256, h <= 256,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            c.image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = rep.representation(using: .png, properties: [:]) else { return }
            let x = UInt16(max(0, c.hotSpot.x)), y = UInt16(max(0, c.hotSpot.y))
            let d = Data([UInt8(x >> 8), UInt8(x & 255), UInt8(y >> 8), UInt8(y & 255)]) + png
            self.queue.async { if d != self.lastCursor { self.lastCursor = d; self.send(Msg.cursor, d); log("cursor \(w)x\(h)") } }
        }
    }

    private func checkClipboard() {
        guard client != nil else { return }
        let pb = NSPasteboard.general
        guard pb.changeCount != clipboardCount else { return }
        clipboardCount = pb.changeCount
        guard wantsClipboard else { return } // clipboard off: nothing copied here leaves the Mac
        // Password managers mark what must not be spread.
        if pb.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) == true { return }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { files.offer(urls); return }
        if let d = ClipboardImages.copied(on: pb) { files.offerImage(d); return }
        if let t = pb.string(forType: .string), t.utf8.count < 4_000_000 { send(Msg.macText, Data(t.utf8)) }
    }
}
