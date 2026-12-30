// The pace of the picture: measures the network by the confirmations from Windows and decides when to send a frame and at what quality.
// Knows nothing about network or video, only numbers: that is why it can be tested with simulated networks (Tests.swift).
import Foundation

final class Pacing {
    /// Replaceable in the tests.
    var nowTime: () -> Double = { ProcessInfo.processInfo.systemUptime }
    private var inFlight = 0
    // When each unconfirmed frame left, and how long the last ones took: that is how the network is seen filling up.
    private var outputs: [(moment: Double, bytes: Int, free: Bool)] = [], delivered = 0, probing = true, unattended = false, baseSeen = 0.0, peak = 0
    private var delays: [Double] = [], sentOut = 0, lastDrop = 0.0, drops = 0, beforeDrop = 0
    private(set) var bandwidth = 0.0, smallestDelay = 1.0
    private var skipped = 0, skippedTotal = 0, skippedMeasuring = 0, skippedNoOutput = 0
    private var recentSmallest = 1.0 // smallest delay since the network's normal was last confirmed

    /// Someone else connected, maybe through another network: forget what was measured.
    func restart() {
        inFlight = 0; skipped = 0; recentSmallest = 1; skippedMeasuring = 0; skippedNoOutput = 0
        delays = []; outputs = []; smallestDelay = 1; sentOut = 0; delivered = 0; probing = true; unattended = false; drops = 0; beforeDrop = 0; peak = 0; bandwidth = 0
    }
    /// The screen changed size: what was on its way no longer counts.
    func empty() { inFlight = 0; outputs = [] }
    /// The picture is back after a pause.
    func resume() { delays = []; baseSeen = nowTime() }

    /// `waitingToLeave`: there is still a picture that has not even entered the network.
    func canSend(waitingToLeave: Bool) -> Bool {
        let nowTime = self.nowTime()
        var pending = outputs.first.map { nowTime - $0.moment } ?? 0
        if pending > 8 { inFlight = 0; outputs = []; pending = 0 }
        // If the oldest frame has waited too long, the network is full: sending another would only add delay.
        if probing ? inFlight > 0 : inFlight >= 30 || pending > smallestDelay + 0.08 {
            skipped += 1; skippedTotal += 1
            if probing { skippedMeasuring += 1 } else if waitingToLeave { skippedNoOutput += 1 }
            return false
        }
        unattended = probing
        inFlight += 1
        return true
    }
    /// The requested frame will not leave after all.
    func gaveUp() { inFlight = max(0, inFlight - 1) }
    func left(_ bytes: Int) {
        outputs.append((nowTime(), bytes, outputs.isEmpty))
        sentOut += bytes
    }
    /// Windows received the oldest frame.
    func confirmed() {
        inFlight = max(0, inFlight - 1)
        if !outputs.isEmpty {
            let nowTime = self.nowTime(), q = outputs.removeFirst(), a = nowTime - q.moment
            delays.append(a)
            recentSmallest = min(recentSmallest, a)
            delivered += q.bytes
            // A large frame that travelled with no queue ahead: the extra time it took tells how much the network delivers.
            if !probing, q.free, q.bytes > 60_000, a - smallestDelay > max(0.006, a / 8) { // a difference too small measures nothing
                let v = Double(q.bytes) * 8 / (a - smallestDelay)
                bandwidth = bandwidth == 0 ? v : bandwidth + (v - bandwidth) * (v > bandwidth ? 0.5 : 0.3)
            }
            // A frame that travelled alone shows the real network delay, without queue.
            if probing && unattended { probing = false; smallestDelay = a; baseSeen = nowTime; recentSmallest = 1 }
            else if a < smallestDelay * 1.1 { smallestDelay = min(a, smallestDelay); baseSeen = nowTime; recentSmallest = 1 }
        }
    }

    /// Called 4 times a second. Returns the new quality, if it should change.
    func adjust(bitrate: Int, limit: Int) -> Int? {
        defer { skipped = 0; sentOut = 0; delivered = 0; delays.removeAll(keepingCapacity: true) }
        // A frame that left and was not confirmed counts too: it is the first sign of a frozen network.
        let nowTime = self.nowTime()
        var worst = delays.isEmpty ? 0 : delays.reduce(0, +) / Double(delays.count)
        if let s = outputs.first { worst = max(worst, nowTime - s.moment) }
        peak = max(delivered, peak * 9 / 10)
        if probing { return nil }
        // The network has not been seen empty for a while: drain it for a moment and measure again.
        // If some frame passed almost without queue, it already showed the network's normal, and there is no need to hold the picture.
        if nowTime - baseSeen > 10 && !delays.isEmpty {
            if recentSmallest < smallestDelay + 0.015 { smallestDelay = recentSmallest; baseSeen = nowTime; recentSmallest = 1 }
            else { probing = true; unattended = false; return nil }
        }
        let slack = worst - smallestDelay, outside = smallestDelay > REMOTE_RTT
        let calm = slack < 0.025 && sentOut * 32 < bitrate / 4
        if outside, bandwidth > 0 {
            // Outside network already measured: never goes past what it showed it can deliver. With a calm screen, rests at half of that, so the next change leaves light.
            let ceiling = max(6_000_000, Int(bandwidth * 0.8)), rest = min(limit, max(6_000_000, Int(min(bandwidth, 200_000_000) * 0.4)))
            if bitrate > ceiling { return max(ceiling, bitrate * 85 / 100) }
            if calm, skipped == 0 { // a skipped frame means a full network, not a calm one
                if bitrate > rest { return max(rest, bitrate * 93 / 100) }
                else if nowTime - lastDrop > 2 { return min(rest, bitrate * 120 / 100) }
                return nil
            }
            if slack < 0.025, skipped == 0, bitrate >= ceiling { return nil }
        } else if outside, calm, bitrate > 6_000_000 {
            return max(6_000_000, bitrate * 93 / 100)
        }
        if slack > 0.06 || skipped > 2 {
            // Goes down close to what the network really delivered, at most every 0.4 s.
            guard nowTime - lastDrop > 0.4 else { return nil }
            // An isolated freeze (lost packet) cuts little; a queue that stays full cuts a lot.
            drops = nowTime - lastDrop < 0.9 ? drops + 1 : 0
            if drops == 0 { beforeDrop = bitrate }
            // A queue that does not empty: what reached the other side is what fits.
            else if bandwidth > 0 { bandwidth = min(bandwidth, max(3_000_000, Double(peak) * 32 * 1.2)) }
            lastDrop = nowTime
            return drops == 0 ? bitrate * 85 / 100 : min(bitrate, max(bitrate * 60 / 100, peak * 32 * 8 / 10))
        } else if slack < 0.025, nowTime - lastDrop > 0.7 {
            // Returns quickly to near where it was; from there on, it only rises on a home network or if the limit is in use.
            if bitrate < beforeDrop * (drops == 0 ? 95 : 70) / 100 { return bitrate * 108 / 100 }
            else if !outside && worst < 0.03 || sentOut * 32 > bitrate / 2 { return bitrate * 105 / 100 }
        }
        return nil
    }

    /// For the log; resets the counts.
    func summary() -> String {
        defer { skippedTotal = 0; skippedMeasuring = 0; skippedNoOutput = 0 }
        return "skipped=\(skippedTotal) measuring=\(skippedMeasuring) noOutput=\(skippedNoOutput) network=\(Int(smallestDelay * 1000))ms fits=\(Int(bandwidth / 1_000_000))M"
    }
}
