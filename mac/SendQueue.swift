// What waits to leave through the network, and the size of the file chunks. Just maths, no network: that is why it can be tested (Tests.swift).
import Foundation

/// Pictures and files wait here, and not inside the connection: that way sound, cursor and replies go ahead of both, and pictures go ahead of files.
struct SendQueue {
    private var images: [Data] = [], files: [Data] = [], inARow = 0
    var hasImage: Bool { !images.isEmpty }
    mutating func picture(_ p: Data) { images.append(p) }
    mutating func file(_ p: Data) { files.append(p) }
    /// Every so many pictures a file chunk goes, so the copy never stops.
    mutating func take() -> Data? {
        if !images.isEmpty, files.isEmpty || inARow < 4 { inARow = files.isEmpty ? 0 : inARow + 1; return images.removeFirst() }
        inARow = 0
        return files.isEmpty ? nil : files.removeFirst()
    }
}

/// Size of each file chunk. There are always up to `window` of them on the way: on a slow network, large chunks would queue ahead of picture and sound.
/// Grows until the network starts to queue and shrinks when the queue goes past that. The fastest round trip of each round is what counts: jitter delays some, a queue delays all.
/// Same maths as in windows/SendQueue.cs.
final class ChunkPacer {
    static let window = 8, smallest = 8 * 1024, largest = 128 * 1024
    private var outputs: [Double] = [], normal = Double.infinity, best = Double.infinity, rounds = 0
    private(set) var length = 16 * 1024

    func left(_ nowTime: Double) { outputs.append(nowTime) }
    func didArrive(_ nowTime: Double) {
        guard !outputs.isEmpty else { return }
        let a = nowTime - outputs.removeFirst()
        normal = min(normal, a); best = min(best, a); rounds += 1
        guard rounds >= Self.window else { return } // one decision per window: before that, what comes back is still from the previous size
        let queue = best - normal
        best = .infinity; rounds = 0
        if queue < 0.012 { length = min(Self.largest, length * 3 / 2) }
        else if queue < 0.03 { length = min(Self.largest, length * 11 / 10) }
        else if queue > 0.06 { length = max(Self.smallest, length * 6 / 10) }
    }
}
