// Screen and sound capture, and HEVC compression.
import AppKit
import CoreMedia
import ScreenCaptureKit
import VideoToolbox

final class Video: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue: DispatchQueue
    private var stream: SCStream?
    private var encoder: VTCompressionSession?
    private var lastItem: CVPixelBuffer?
    private var lastAt = 0.0
    /// While the Mac's screens rearrange themselves, the viewer keeps seeing the last good picture.
    var holding = false, rightScreen: CGDirectDisplayID?
    /// While the password goes in by itself, the lock screen is not sent to Windows.
    var hiding = false { didSet { if oldValue && !hiding { keyframe() } } }
    private var refinements = 0
    private var requestKeyframe = true
    private var timer: DispatchSourceTimer?
    private var generation = 0
    private var captured = 0, compressed = 0, bytes = 0, time = 0.0
    private(set) var bitrate = 20_000_000
    private var compressing = 0, clock = CMTime(value: 0, timescale: 90000), lastSignIn = 0.0
    var canSend: () -> Bool = { false }
    var onGiveUp: () -> Void = {}
    var onCompressed: (Bool, Data) -> Void = { _, _ in }
    var onScreenChanged: (Int, Int) -> Void = { _, _ in }
    var onFailure: (String) -> Void = { _ in }
    var withSound = true
    var onAudio: (Data) -> Void = { _ in }

    init(queue: DispatchQueue) { self.queue = queue }

    /// Ceiling chosen by whoever connected.
    private(set) var limit = BITRATE_MAX
    /// `begin`: a new connection, with no measure of the network yet. In the middle of a session only the ceiling changes: going back to the initial value would raise the quality on a full network.
    func setLimit(_ mbps: Int, begin: Bool = false) {
        limit = min(max(mbps * 1_000_000, BITRATE_MIN), BITRATE_MAX)
        setBitrate(begin ? 20_000_000 : bitrate)
    }

    /// What the person saw last; nothing, if it was still the lock screen.
    var toBackdrop: CVPixelBuffer? { hiding ? nil : lastItem }

    func keyframe() { requestKeyframe = true; refinements = 0; if let u = lastItem { compress(u) } }

    func start() {
        stopAll()
        generation += 1
        let g = generation
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, failure in
            self.queue.async {
                guard g == self.generation else { return }
                guard let screen = content?.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content?.displays.first else {
                    self.onFailure(Language.notice("No access to the screen:") + " " + (failure?.localizedDescription ?? Language.notice("no display found")))
                    return
                }
                self.open(screen, g)
            }
        }
    }

    #if TESTING
    /// Synthetic picture scrolling at 60 frames per second, to measure compression and network without capturing the screen.
    func startTest(_ w: Int, _ h: Int) {
        guard createEncoder(w, h) else { return }
        onScreenChanged(w, h)
        var noise = [UInt8](repeating: 0, count: w * h * 2)
        for i in stride(from: 0, to: noise.count, by: 6) { let v: UInt8 = Int.random(in: 0..<5) == 0 ? 40 : 220; for k in 0..<min(6, noise.count - i) { noise[i + k] = v } }
        // Height 1442 = ordinary use, with real text: 9 s almost still, 3 s scrolling, and the whole page changes.
        let usage = h == 1442
        if usage { noise.withUnsafeMutableBytes { r in
            let c = CGContext(data: r.baseAddress!, width: w, height: h * 2, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            NSColor.white.set(); NSRect(x: 0, y: 0, width: w, height: h * 2).fill()
            let ps = "connection remote desktop screen Mac network frame sharpness speed window file text server user password compile function value return".split(separator: " ")
            for col in 0..<4 { for l in 0..<143 { let x = (0..<14).map { _ in String(ps.randomElement()!) }.joined(separator: " ")
                NSAttributedString(string: String(x.prefix(105)), attributes: [.font: NSFont.systemFont(ofSize: 14)]).draw(at: NSPoint(x: 20 + col * 860, y: 10 + l * 20)) } }
        } }
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey: w,
            kCVPixelBufferHeightKey: h, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &pool)
        var n = 0
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1.0 / 60)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &pb)
            guard let pb else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0)!, sy = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), uv = CVPixelBufferGetBaseAddressOfPlane(pb, 1)!
            let phase = n % 720, idle = usage && phase < 540
            if idle, phase != 0, n % 6 != 0 { n += 1; return }
            let jump = usage ? ((n / 720 * 577 + (idle ? 0 : (phase - 540) * 8)) % h) * w : (n * 8 % h) * w
            noise.withUnsafeBytes { r in for l in 0..<h { memcpy(y + l * sy, r.baseAddress! + jump + l * w, w) }
                // Height 1088 = besides the scrolling text, a 640x360 video that changes entirely every frame.
                if h == 1088 { let k = Int.random(in: 0..<(w * h)); for l in 0..<360 { memcpy(y + (l + 100) * sy + 200, r.baseAddress! + k + l * w, 640) } } }
            if idle { for l in 0..<30 { memset(y + (l + 700) * sy + 900, n / 6 % 2 == 0 ? 40 : 220, 14) } }
            memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(pb, 1) * h / 2)
            CVPixelBufferUnlockBaseAddress(pb, [])
            n += 1
            self.captured += 1
            self.compress(pb)
        }
        t.resume()
        timer = t
    }
    #endif

    private func open(_ screen: SCDisplay, _ g: Int) {
        let mode = CGDisplayCopyDisplayMode(screen.displayID)
        let w = (mode?.pixelWidth ?? screen.width) & ~1, h = (mode?.pixelHeight ?? screen.height) & ~1
        guard createEncoder(w, h) else { onFailure(Language.notice("Could not start video compression")); return }
        let c = SCStreamConfiguration()
        c.width = w
        c.height = h
        c.minimumFrameInterval = CMTime(value: 1, timescale: 120) // slack: asking for exactly 60 makes the capture skip frames
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        c.colorSpaceName = CGColorSpace.sRGB
        c.showsCursor = false // the cursor goes separately and is drawn on Windows, without delay
        c.queueDepth = 6
        c.capturesAudio = withSound
        c.sampleRate = 48000
        c.channelCount = 2
        c.excludesCurrentProcessAudio = true
        let s = SCStream(filter: SCContentFilter(display: screen, excludingWindows: []), configuration: c, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            if withSound { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        } catch { onFailure(error.localizedDescription); return }
        stream = s
        onScreenChanged(w, h)
        s.startCapture { failure in
            if let failure { self.queue.async { if g == self.generation { self.onFailure(Language.notice("Capture:") + " \(failure.localizedDescription)") } } }
        }
        // Still screen: recompresses the last frame a few times, so the text gets sharp.
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1)
        t.setEventHandler { [weak self] in
            guard let self, let u = self.lastItem, self.refinements < (self.bitrate < 15_000_000 ? 15 : 6) else { return }
            if ProcessInfo.processInfo.systemUptime - self.lastAt > 0.1, self.compress(u) { self.refinements += 1 }
        }
        t.resume()
        timer = t
        log("capture started \(w)x\(h)")
    }

    func stopAll() {
        generation += 1
        timer?.cancel(); timer = nil
        stream?.stopCapture { _ in }
        stream = nil
        if let e = encoder { VTCompressionSessionInvalidate(e) }
        encoder = nil
        lastItem = nil
        requestKeyframe = true
    }

    private func createEncoder(_ w: Int, _ h: Int) -> Bool {
        let spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
        var s: VTCompressionSession?
        let r = VTCompressionSessionCreate(allocator: nil, width: Int32(w), height: Int32(h), codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: spec, imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &s)
        guard r == noErr, let s else { log("encoder: error \(r)"); return false }
        func set(_ k: CFString, _ v: Any) {
            let r = VTSessionSetProperty(s, key: k, value: v as CFTypeRef)
            if r != noErr { log("encoder: \(k) not accepted (\(r))") }
        }
        set(kVTCompressionPropertyKey_RealTime, true)
        set(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, w * h > 6_000_000) // in 4K, the highest quality cannot keep up with 60 frames
        set(kVTCompressionPropertyKey_AllowFrameReordering, false)
        set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_HEVC_Main_AutoLevel)
        set(kVTCompressionPropertyKey_ExpectedFrameRate, 60)
        set(kVTCompressionPropertyKey_MaxKeyFrameInterval, 36000)
        set(kVTCompressionPropertyKey_AverageBitRate, bitrate)
        set(kVTCompressionPropertyKey_ColorPrimaries, kCMFormatDescriptionColorPrimaries_ITU_R_709_2)
        set(kVTCompressionPropertyKey_TransferFunction, kCMFormatDescriptionTransferFunction_ITU_R_709_2)
        set(kVTCompressionPropertyKey_YCbCrMatrix, kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
        VTCompressionSessionPrepareToEncodeFrames(s)
        encoder = s
        compressing = 0
        return true
    }

    /// Summary since the last call, for the log.
    func summary() -> String? {
        defer { captured = 0; compressed = 0; bytes = 0; time = 0 }
        guard compressed > 30 else { return nil }
        return "captured=\(captured) compressed=\(compressed) ms=\(String(format: "%.1f", time / Double(compressed) * 1000)) kB=\(bytes / 1000) target=\(bitrate / 1_000_000)M"
    }

    func setBitrate(_ created: Int) {
        let n = min(max(created, BITRATE_MIN), limit)
        guard n != bitrate else { return }
        bitrate = n
        if let e = encoder { VTSessionSetProperty(e, key: kVTCompressionPropertyKey_AverageBitRate, value: n as CFNumber) }
    }

    func stream(_ s: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of kind: SCStreamOutputType) {
        if s === stream, kind == .audio { listen(sample); return }
        guard s === stream, kind == .screen, let img = CMSampleBufferGetImageBuffer(sample),
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        if holding { return }
        if let rightScreen, CGMainDisplayID() != rightScreen { return }
        lastItem = img
        lastAt = ProcessInfo.processInfo.systemUptime
        refinements = 0
        captured += 1
        compress(img)
    }

    /// Sound in 16-bit PCM; silence is not sent. In data saver, it goes in 24 kHz mono.
    private func listen(_ a: CMSampleBuffer) {
        let n = CMSampleBufferGetNumSamples(a)
        guard n > 0 else { return }
        try? a.withAudioBufferList { list, _ in
            guard list.count > 0, let p0 = list[0].mData?.assumingMemoryBound(to: Float32.self) else { return }
            let interleaved = list.count == 1 && list[0].mNumberChannels == 2
            let p1 = list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float32.self) : nil
            func e(_ i: Int) -> Float { interleaved ? p0[i * 2] : p0[i] }
            func d(_ i: Int) -> Float { interleaved ? p0[i * 2 + 1] : (p1 ?? p0)[i] }
            func i16(_ v: Float) -> Int16 { Int16(max(-1, min(1, v)) * 32767) }
            var pcm: [Int16] = []
            let lightweight = limit <= 6_000_000
            if lightweight { for i in stride(from: 0, to: n - 1, by: 2) { pcm.append(i16((e(i) + d(i) + e(i + 1) + d(i + 1)) / 4)) } }
            else { pcm.reserveCapacity(n * 2); for i in 0..<n { pcm.append(i16(e(i))); pcm.append(i16(d(i))) } }
            guard pcm.contains(where: { $0 != 0 }) else { return }
            var m = Data(); m.appendBE(lightweight ? 24000 : 48000); m.append(lightweight ? 1 : 2)
            pcm.withUnsafeBytes { m.append(contentsOf: $0) }
            onAudio(m)
        }
    }

    func stream(_ s: SCStream, didStopWithError failure: Error) {
        queue.async {
            guard s === self.stream else { return }
            log("capture stopped: \(failure.localizedDescription)")
            self.stopAll()
            let g = self.generation
            self.queue.asyncAfter(deadline: .now() + 1) { if g == self.generation { self.start() } }
        }
    }

    /// The frame is dropped BEFORE compressing when the network lags: that way the sequence never breaks.
    @discardableResult
    private func compress(_ img: CVPixelBuffer) -> Bool {
        // At most two frames inside the compressor: a queue there is just delay.
        guard !hiding, let e = encoder, compressing < 2, canSend() else { return false }
        let choices = requestKeyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        requestKeyframe = false
        let g = generation, beginning = ProcessInfo.processInfo.systemUptime
        // The compressor gives more bytes to a frame that comes after a pause. Limiting the pause avoids a huge frame on a weak network.
        clock = clock + CMTime(seconds: min(max(beginning - lastSignIn, 1.0 / 120), 1.0 / 40), preferredTimescale: 90000)
        lastSignIn = beginning
        compressing += 1
        let r = VTCompressionSessionEncodeFrame(e, imageBuffer: img, presentationTimeStamp: clock,
            duration: .invalid, frameProperties: choices, infoFlagsOut: nil) { status, _, output in
            guard status == noErr, let output, let (key, payload) = Self.annexB(output) else {
                self.queue.async { guard g == self.generation else { return }; self.compressing -= 1; self.requestKeyframe = true; self.onGiveUp() }
                return
            }
            let lasted = ProcessInfo.processInfo.systemUptime - beginning
            self.queue.async {
                guard g == self.generation else { return }
                self.compressing -= 1; self.compressed += 1; self.bytes += payload.count; self.time += lasted
                self.onCompressed(key, payload)
            }
        }
        if r != noErr { requestKeyframe = true; compressing -= 1; onGiveUp() }
        return r == noErr
    }

    private static func annexB(_ a: CMSampleBuffer) -> (Bool, Data)? {
        guard let block = CMSampleBufferGetDataBuffer(a) else { return nil }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(a, createIfNecessary: false) as? [[CFString: Any]]
        let key = !((attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false)
        let beginning: [UInt8] = [0, 0, 0, 1]
        var out = Data()
        if key, let f = CMSampleBufferGetFormatDescription(a) {
            var n = 0
            CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: 0, parameterSetPointerOut: nil,
                parameterSetSizeOut: nil, parameterSetCountOut: &n, nalUnitHeaderLengthOut: nil)
            for i in 0..<n {
                var p: UnsafePointer<UInt8>?
                var size = 0
                CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p,
                    parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                if let p { out.append(contentsOf: beginning); out.append(p, count: size) }
            }
        }
        let total = CMBlockBufferGetDataLength(block)
        var b = [UInt8](repeating: 0, count: total)
        guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: total, destination: &b) == noErr else { return nil }
        var i = 0
        while i + 4 <= total {
            let n = Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard n > 0, i + 4 + n <= total else { return nil }
            out.append(contentsOf: beginning)
            out.append(contentsOf: b[(i + 4)..<(i + 4 + n)])
            i += 4 + n
        }
        return (key, out)
    }
}
