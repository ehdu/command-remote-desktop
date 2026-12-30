// Copies files both ways, in confirmed chunks so as not to delay the video.
import AppKit

/// The names in quotes travel over the network and must never change.
struct FileItem: Codable {
    var name: String; var size: Int64; var folder: Bool
    enum CodingKeys: String, CodingKey { case name = "nome", size = "tam", folder = "pasta" }
}
/// picture: a PNG that was copied as a picture, not as a file. An old version ignores the mark and gets the file.
struct FileList: Codable {
    var id: UInt32; var items: [FileItem]; var picture: Bool?; var continues: Bool?
    enum CodingKeys: String, CodingKey { case id, items = "itens", picture = "imagem", continues = "segue" }
}

final class FileTransfers {
    // Its own queue: opening a file may wait for a macOS permission, and picture and keyboard must not stop along with it.
    private let queue = DispatchQueue(label: "command-remote.arquivos", qos: .userInitiated)
    private let send: (UInt8, Data) -> Void
    #if TESTING
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("command-remote-test-\(getpid())", isDirectory: true)
    func waitFor() { queue.sync {} }
    #else
    private let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.command-remote-desktop", isDirectory: true)
    #endif
    private var storedOnes: Set<String> = [] // they may be on the clipboard: they stay for up to a day
    private let fm = FileManager.default
    /// Puts the files on the Mac's clipboard and tells Windows.
    var onPlace: ([NSURL], Data) -> Void = { _, _ in }
    var onPlaceImage: (Data, Data) -> Void = { _, _ in }

    // receiving from Windows
    private var rec: (list: FileList, folder: URL, i: Int, missing: Int64, h: FileHandle?)?
    // offered to Windows
    private var offered: (list: FileList, urls: [URL])?
    private var nextOffer: UInt32 = 1
    private var env: (o: (list: FileList, urls: [URL]), id: UInt32, i: Int, h: FileHandle?, missing: Int64, flight: Int)?
    private var pacer = ChunkPacer() // of the copy being sent
    private var nowTime: Double { ProcessInfo.processInfo.systemUptime }

    init(send: @escaping (UInt8, Data) -> Void) {
        self.send = send
        storedOnes = Set((try? fm.contentsOfDirectory(atPath: root.path)) ?? [])
        clear()
    }

    /// The app stays open for weeks: from time to time it deletes the copies already pasted. Only the last one can still be pasted again.
    func clear(_ nowTime: Date = .now) {
        queue.async { [self] in
            var inUse: Set<String> = ["espera"]
            if let r = rec { inUse.insert(r.folder.lastPathComponent) }
            for u in (offered?.urls ?? []) + (env?.o.urls ?? []) { inUse.insert(u.deletingLastPathComponent().lastPathComponent) }
            func moved(_ u: URL) -> Date { (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date ?? nowTime }
            for v in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where !inUse.contains(v.lastPathComponent) {
                let inside = (try? fm.contentsOfDirectory(at: v, includingPropertiesForKeys: nil)) ?? []
                let moment = inside.map(moved).reduce(moved(v), max)
                if nowTime.timeIntervalSince(moment) > (storedOnes.contains(v.lastPathComponent) ? 86400 : 3600) { try? fm.removeItem(at: v) }
            }
        }
    }

    /// The copy coming from Windows will not finish: do not leave the piece on disk.
    private func discard() {
        guard let r = rec else { return }
        rec = nil
        try? r.h?.close(); try? fm.removeItem(at: r.folder)
    }

    func stopAll() {
        queue.async { [self] in
            discard()
            try? env?.h?.close(); env = nil
            offered = nil
        }
    }

    private func failure(_ t: String) { log("files: \(t)"); send(Msg.fileError, Data(t.utf8)) }

    func handle(_ kind: UInt8, _ d: Data) { queue.async { self.perform(kind, d) } }

    private func perform(_ kind: UInt8, _ d: Data) {
        switch kind {
        case Msg.fileStart: begin(d)
        case Msg.fileData where d.count >= 4: save(d.u32(0), d.dropFirst(4))
        case Msg.fileEnd where d.count == 4: conclude(d.u32(0))
        case Msg.fileAck where d.count == 4: if env?.id == d.u32(0) { pacer.didArrive(nowTime); env!.flight -= 1; pump() }
        case Msg.fileRequest where d.count == 4:
            guard let o = offered, o.list.id == d.u32(0) else { failure(Language.notice("Those files are no longer copied on the Mac.")); return }
            try? env?.h?.close()
            env = (o, o.list.id, -1, nil, 0, 0); pacer = ChunkPacer()
            pump()
        case Msg.fileCancel:
            try? env?.h?.close(); env = nil
            discard()
        default: break
        }
    }

    // MARK: Windows -> Mac

    private func begin(_ d: Data) {
        discard()
        guard let l = try? JSONDecoder().decode(FileList.self, from: d) else { failure(Language.notice("Invalid file list.")); return }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var total: Int64 = 0
            for i in l.items {
                let parts = i.name.split(separator: "/", omittingEmptySubsequences: false)
                guard i.size >= 0, !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.contains("\0") }) else { try? fm.removeItem(at: folder); failure(Language.notice("Invalid file name.")); return }
                let (sum, overflowed) = total.addingReportingOverflow(i.size)
                total = overflowed ? .max : sum // absurd size: falls into "not enough space", instead of crashing the app
            }
            let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
            guard total < free else { try? fm.removeItem(at: folder); failure(Language.notice("There is no space on the Mac.")); return }
            rec = (l, folder, -1, 0, nil)
            try advance()
        } catch { discard(); failure(error.localizedDescription) }
    }

    /// Opens the next file with content, creating empty folders and files along the way.
    private func advance() throws {
        while var r = rec, r.missing == 0 {
            try r.h?.close(); r.h = nil
            r.i += 1
            guard r.i < r.list.items.count else { rec = r; return }
            let item = r.list.items[r.i], u = r.folder.appendingPathComponent(item.name)
            if item.folder { try fm.createDirectory(at: u, withIntermediateDirectories: true) } else {
                try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard fm.createFile(atPath: u.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
                if item.size > 0 { r.h = try FileHandle(forWritingTo: u); r.missing = item.size }
            }
            rec = r
        }
    }

    private func save(_ id: UInt32, _ payload: Data) {
        guard rec?.list.id == id else { return }
        var d = payload
        do {
            while !d.isEmpty {
                guard let h = rec?.h, let missing = rec?.missing, missing > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let n = Int(min(Int64(d.count), missing))
                try h.write(contentsOf: d.prefix(n))
                d = d.dropFirst(n)
                rec!.missing -= Int64(n)
                if rec!.missing == 0 { try advance() }
            }
            send(Msg.fileAckMac, id4(id))
        } catch { discard(); failure(Language.notice("Could not write on the Mac:") + " \(error.localizedDescription)") }
    }

    private func conclude(_ id: UInt32) {
        guard let r = rec, r.list.id == id else { return }
        guard r.i >= r.list.items.count else { discard(); failure(Language.notice("The copy arrived incomplete.")); return }
        rec = nil
        storedOnes = [r.folder.lastPathComponent] // the previous ones left the clipboard
        let atTop = r.list.items.filter { !$0.name.contains("/") }.map { r.folder.appendingPathComponent($0.name) as NSURL }
        log("files received: \(r.list.items.count)")
        if r.list.picture == true, let u = atTop.first as URL?, let png = try? Data(contentsOf: u) { try? fm.removeItem(at: r.folder); onPlaceImage(png, id4(id)) } else { onPlace(atTop, id4(id)) }
    }

    // MARK: Mac -> Windows

    /// A picture was copied on the Mac: it becomes a temporary PNG and goes on like the files.
    func offerImage(_ payload: Data) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            guard let png = ClipboardImages.png(payload) else { return }
            let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true), u = folder.appendingPathComponent(Language.notice("Image") + ".png")
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try png.write(to: u)
                offer([u], picture: true)
            } catch { log("picture copied: \(error.localizedDescription)") }
        }
    }

    /// Files were copied on the Mac: tells Windows, without sending the content yet.
    func offer(_ urls: [URL], picture: Bool? = nil) {
        DispatchQueue.global().async {
            var items: [FileItem] = [], paths: [URL] = []
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
            func addSizes(_ u: URL, _ name: String) {
                guard items.count <= 20000, let v = try? u.resourceValues(forKeys: keys), v.isSymbolicLink != true else { return }
                if v.isDirectory == true {
                    items.append(FileItem(name: name, size: 0, folder: true)); paths.append(u)
                    for f in (try? self.fm.contentsOfDirectory(at: u, includingPropertiesForKeys: Array(keys))) ?? [] {
                        addSizes(f, name + "/" + f.lastPathComponent.precomposedStringWithCanonicalMapping)
                    }
                } else if v.isRegularFile == true {
                    items.append(FileItem(name: name, size: Int64(v.fileSize ?? 0), folder: false)); paths.append(u)
                }
            }
            for u in urls { addSizes(u, u.lastPathComponent.precomposedStringWithCanonicalMapping) }
            self.queue.async {
                guard !items.isEmpty else { return }
                guard items.count <= 20000 else { self.failure(Language.notice("Too many files to copy at once.")); return }
                let l = FileList(id: self.nextOffer, items: items, picture: picture, continues: true)
                self.nextOffer += 1
                self.offered = (l, paths)
                if let j = try? JSONEncoder().encode(l) { self.send(Msg.fileOffer, j) }
            }
        }
    }

    private func pump() {
        do {
            while var e = env, e.flight < ChunkPacer.window {
                let o = e.o // the copy they asked for, even if something else was copied meanwhile
                while e.missing == 0 {
                    try e.h?.close(); e.h = nil
                    e.i += 1
                    if e.i >= o.list.items.count { env = nil; log("files sent: \(o.list.items.count)"); send(Msg.fileEndMac, id4(e.id)); return }
                    let item = o.list.items[e.i]
                    if !item.folder && item.size > 0 { e.h = try FileHandle(forReadingFrom: o.urls[e.i]); e.missing = item.size }
                }
                guard let b = try e.h?.read(upToCount: Int(min(e.missing, Int64(pacer.length)))), !b.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                e.missing -= Int64(b.count)
                e.flight += 1
                env = e
                pacer.left(nowTime)
                send(Msg.fileDataMac, id4(e.id) + b)
            }
        } catch { try? env?.h?.close(); env = nil; failure(Language.notice("Could not read on the Mac:") + " \(error.localizedDescription)") }
    }

    private func id4(_ v: UInt32) -> Data { var d = Data(); d.appendBE(v); return d }
}
