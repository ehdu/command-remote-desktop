// Locking the Mac and blacking out the monitor.
import AppKit

enum Privacy {
    #if TESTING
    private static var failures = Int(ProcessInfo.processInfo.environment["LOCK_FAILS"] ?? "") ?? 0 // how many times the lock fails before it works
    #endif
    static func isLocked() -> Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    /// Same as Apple menu > Lock Screen. The callback says whether it really locked.
    static func lock(_ queue: DispatchQueue, _ isReady: @escaping (Bool) -> Void) {
        #if TESTING
        if failures > 0 { failures -= 1; log("lock failed on purpose"); queue.async { isReady(false) }; return }
        log("WOULD LOCK"); queue.async { isReady(true) }
        #else
        if isLocked() { queue.async { isReady(true) }; return }
        if let l = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW), let f = dlsym(l, "SACLockScreenImmediate") {
            typealias F = @convention(c) () -> Int32
            _ = unsafeBitCast(f, to: F.self)()
        }
        func look(_ tries: Int) {
            if isLocked() || tries >= 30 { isReady(isLocked()); return }
            queue.asyncAfter(deadline: .now() + 0.1) { look(tries + 1) }
        }
        queue.async { look(0) }
        #endif
    }

    /// Turns the real monitors black. Only the output to the monitor changes: the captured picture stays normal.
    /// If the app closes or crashes, macOS undoes it by itself.
    static func blackOut(minus virtual: CGDirectDisplayID?) -> Int {
        #if TESTING
        return 1
        #else
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0, doneOnes = 0
        guard CGGetOnlineDisplayList(16, &ids, &n) == .success else { return 0 }
        for id in ids.prefix(Int(n)) where id != virtual {
            if CGSetDisplayTransferByFormula(id, 0, 0, 1, 0, 0, 1, 0, 0, 1) == .success { doneOnes += 1 }
        }
        return doneOnes
        #endif
    }

    static func lightUp() {
        #if !TESTING
        CGDisplayRestoreColorSyncSettings()
        #endif
    }
}

/// Mark on disk: there is a remote session that asked to lock the Mac at the end. If the app crashes, whoever opens next still knows it.
/// Valid only until the Mac restarts, because then the session is over.
enum LockMarker {
    #if TESTING
    static let location = FileManager.default.temporaryDirectory.appendingPathComponent("command-remote-test-lock")
    #else
    static let location = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.command-remote-desktop/bloquear")
    #endif

    /// Changes every time the Mac boots.
    private static let link: String = {
        var n = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &n, nil, 0) == 0, n > 1 else { return "?" }
        var b = [UInt8](repeating: 0, count: n)
        guard sysctlbyname("kern.bootsessionuuid", &b, &n, nil, 0) == 0 else { return "?" }
        return String(decoding: b.prefix { $0 != 0 }, as: UTF8.self)
    }()

    static var exists: Bool {
        guard let t = try? String(contentsOf: location, encoding: .utf8) else { return false }
        if t == link { return true }
        log("lock marker from before the Mac restarted: ignored")
        clear()
        return false
    }
    static func setMark() {
        do {
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try link.write(to: location, atomically: true, encoding: .utf8)
        } catch { log("lock marker: \(error.localizedDescription)") }
    }
    static func clear() { try? FileManager.default.removeItem(at: location) }
}
