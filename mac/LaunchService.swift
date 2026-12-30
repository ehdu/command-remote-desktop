// The macOS service (launchd) opens the app with the session and reopens it if it crashes. That only holds for the copy the service itself opened.
import Foundation

enum LaunchService {
    /// When permissions are granted, macOS closes the app and reopens it outside the service; opening from Finder is the same.
    /// In that case, asks the service to open the app. Returns true if it took over: this copy must leave.
    static func takeOver(folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"),
                        installed: String = "/Applications/", logFile: URL = installedLog) -> Bool {
        guard let name = Bundle.main.bundleIdentifier, let me = Bundle.main.executableURL?.resolvingSymlinksInPath(),
              ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] != name else { return false }
        let plist = folder.appendingPathComponent(name + ".plist"), domain = "gui/\(getuid())"
        let target = (NSDictionary(contentsOf: plist)?["ProgramArguments"] as? [String])?.first.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        if target != me.path {
            // Only the installer's copy creates the service or takes it from another. A freshly built one opens normally.
            guard me.path.hasPrefix(installed) else { return false }
            let d: NSDictionary = ["Label": name, "ProgramArguments": [me.path], "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false],
                                   "ProcessType": "Interactive", "LimitLoadToSessionType": "Aqua", "StandardErrorPath": logFile.path]
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try d.write(to: plist)
            } catch { return false }
            _ = launchctl("bootout", "\(domain)/\(name)")
            for _ in 0..<30 where launchctl("print", "\(domain)/\(name)") { usleep(100_000) } // the old copy takes a moment to leave
        }
        return launchctl("kickstart", "\(domain)/\(name)") || launchctl("bootstrap", domain, plist.path)
    }

    /// Where the installer's copy writes. Does not let it grow forever.
    static let installedLog = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Command Remote Desktop.log")
    /// Keeps the end, which is what helps to find a problem. launchd opens the file to append, so it can be shortened with the app open.
    static func trimLog(_ u: URL = installedLog, maximum: Int = 2_000_000, keeps: Int = 200_000) {
        let t = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
        guard t > maximum, let h = try? FileHandle(forReadingFrom: u) else { return }
        try? h.seek(toOffset: UInt64(t - keeps))
        var end = (try? h.readToEnd()) ?? Data()
        try? h.close()
        if let n = end.firstIndex(of: 10) { end = end.suffix(from: n + 1) } // whole lines only
        truncate(u.path, 0)
        let f = open(u.path, O_WRONLY | O_APPEND)
        guard f >= 0 else { return }
        _ = end.withUnsafeBytes { write(f, $0.baseAddress, $0.count) }
        close(f)
    }

    private static func launchctl(_ parts: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = parts
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
