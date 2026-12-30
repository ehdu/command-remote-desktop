// Captura da tela e do som, e compressao em HEVC.
import AppKit
import CoreMedia
import ScreenCaptureKit
import VideoToolbox

final class Video: NSObject, SCStreamOutput, SCStreamDelegate {
    private let fila: DispatchQueue
    private var stream: SCStream?
    private var encoder: VTCompressionSession?
    private var ultimo: CVPixelBuffer?
    private var ultimoEm = 0.0
    /// Enquanto as telas do Mac se reorganizam, quem assiste continua vendo a ultima imagem boa.
    var segurando = false, telaCerta: CGDirectDisplayID?
    /// Enquanto a senha entra sozinha, a tela de bloqueio nao vai para o Windows.
    var escondendo = false { didSet { if oldValue && !escondendo { quadroChave() } } }
    private var reforcos = 0
    private var pedirChave = true
    private var timer: DispatchSourceTimer?
    private var geracao = 0
    private var capturados = 0, comprimidos = 0, bytes = 0, tempo = 0.0
    private(set) var bitrate = 20_000_000
    private var comprimindo = 0, relogio = CMTime(value: 0, timescale: 90000), ultimaEntrada = 0.0
    var podeEnviar: () -> Bool = { false }
    var aoDesistir: () -> Void = {}
    var aoComprimir: (Bool, Data) -> Void = { _, _ in }
    var aoMudarTela: (Int, Int) -> Void = { _, _ in }
    var aoFalhar: (String) -> Void = { _ in }
    var comSom = true
    var aoOuvir: (Data) -> Void = { _ in }

    init(fila: DispatchQueue) { self.fila = fila }

    /// Teto escolhido por quem conectou.
    private(set) var limite = BITRATE_MAX
    /// `comecar`: conexao nova, ainda sem medida da rede. No meio da sessao so o teto muda: voltar ao valor inicial subiria a qualidade numa rede cheia.
    func mudarLimite(_ mbps: Int, comecar: Bool = false) {
        limite = min(max(mbps * 1_000_000, BITRATE_MIN), BITRATE_MAX)
        mudarBitrate(comecar ? 20_000_000 : bitrate)
    }

    /// O que a pessoa via por ultimo; nada, se ainda era a tela de bloqueio.
    var paraFundo: CVPixelBuffer? { escondendo ? nil : ultimo }

    func quadroChave() { pedirChave = true; reforcos = 0; if let u = ultimo { comprimir(u) } }

    func iniciar() {
        parar()
        geracao += 1
        let g = geracao
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { conteudo, erro in
            self.fila.async {
                guard g == self.geracao else { return }
                guard let tela = conteudo?.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? conteudo?.displays.first else {
                    self.aoFalhar(Idioma.aviso("Sem acesso à tela:") + " " + (erro?.localizedDescription ?? Idioma.aviso("nenhum monitor encontrado")))
                    return
                }
                self.abrir(tela, g)
            }
        }
    }

    #if TESTE
    /// Imagem sintetica rolando a 60 quadros por segundo, para medir compressao e rede sem capturar a tela.
    func iniciarTeste(_ w: Int, _ h: Int) {
        guard criarEncoder(w, h) else { return }
        aoMudarTela(w, h)
        var ruido = [UInt8](repeating: 0, count: w * h * 2)
        for i in stride(from: 0, to: ruido.count, by: 6) { let v: UInt8 = Int.random(in: 0..<5) == 0 ? 40 : 220; for k in 0..<min(6, ruido.count - i) { ruido[i + k] = v } }
        // Altura 1442 = uso comum, com texto de verdade: 9 s quase parado, 3 s rolando, e a pagina troca inteira.
        let uso = h == 1442
        if uso { ruido.withUnsafeMutableBytes { r in
            let c = CGContext(data: r.baseAddress!, width: w, height: h * 2, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            NSColor.white.set(); NSRect(x: 0, y: 0, width: w, height: h * 2).fill()
            let ps = "conexão mesa remota tela Mac rede quadro nitidez velocidade janela arquivo texto servidor usuário senha compilar função valor retorno".split(separator: " ")
            for col in 0..<4 { for l in 0..<143 { let x = (0..<14).map { _ in String(ps.randomElement()!) }.joined(separator: " ")
                NSAttributedString(string: String(x.prefix(105)), attributes: [.font: NSFont.systemFont(ofSize: 14)]).draw(at: NSPoint(x: 20 + col * 860, y: 10 + l * 20)) } }
        } }
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey: w,
            kCVPixelBufferHeightKey: h, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &pool)
        var n = 0
        let t = DispatchSource.makeTimerSource(queue: fila)
        t.schedule(deadline: .now(), repeating: 1.0 / 60)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &pb)
            guard let pb else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0)!, sy = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), uv = CVPixelBufferGetBaseAddressOfPlane(pb, 1)!
            let fase = n % 720, parado = uso && fase < 540
            if parado, fase != 0, n % 6 != 0 { n += 1; return }
            let salto = uso ? ((n / 720 * 577 + (parado ? 0 : (fase - 540) * 8)) % h) * w : (n * 8 % h) * w
            ruido.withUnsafeBytes { r in for l in 0..<h { memcpy(y + l * sy, r.baseAddress! + salto + l * w, w) }
                // Altura 1088 = alem do texto rolando, um video de 640x360 que muda inteiro a cada quadro.
                if h == 1088 { let k = Int.random(in: 0..<(w * h)); for l in 0..<360 { memcpy(y + (l + 100) * sy + 200, r.baseAddress! + k + l * w, 640) } } }
            if parado { for l in 0..<30 { memset(y + (l + 700) * sy + 900, n / 6 % 2 == 0 ? 40 : 220, 14) } }
            memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(pb, 1) * h / 2)
            CVPixelBufferUnlockBaseAddress(pb, [])
            n += 1
            self.capturados += 1
            self.comprimir(pb)
        }
        t.resume()
        timer = t
    }
    #endif

    private func abrir(_ tela: SCDisplay, _ g: Int) {
        let modo = CGDisplayCopyDisplayMode(tela.displayID)
        let w = (modo?.pixelWidth ?? tela.width) & ~1, h = (modo?.pixelHeight ?? tela.height) & ~1
        guard criarEncoder(w, h) else { aoFalhar(Idioma.aviso("Não foi possível iniciar a compressão de vídeo")); return }
        let c = SCStreamConfiguration()
        c.width = w
        c.height = h
        c.minimumFrameInterval = CMTime(value: 1, timescale: 120) // folga: pedir exatos 60 faz a captura pular quadros
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        c.colorSpaceName = CGColorSpace.sRGB
        c.showsCursor = false // o cursor vai separado e e desenhado no Windows, sem atraso
        c.queueDepth = 6
        c.capturesAudio = comSom
        c.sampleRate = 48000
        c.channelCount = 2
        c.excludesCurrentProcessAudio = true
        let s = SCStream(filter: SCContentFilter(display: tela, excludingWindows: []), configuration: c, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: fila)
            if comSom { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: fila) }
        } catch { aoFalhar(error.localizedDescription); return }
        stream = s
        aoMudarTela(w, h)
        s.startCapture { erro in
            if let erro { self.fila.async { if g == self.geracao { self.aoFalhar(Idioma.aviso("Captura:") + " \(erro.localizedDescription)") } } }
        }
        // Tela parada: recomprime o ultimo quadro algumas vezes, para o texto ficar nitido.
        let t = DispatchSource.makeTimerSource(queue: fila)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1)
        t.setEventHandler { [weak self] in
            guard let self, let u = self.ultimo, self.reforcos < (self.bitrate < 15_000_000 ? 15 : 6) else { return }
            if ProcessInfo.processInfo.systemUptime - self.ultimoEm > 0.1, self.comprimir(u) { self.reforcos += 1 }
        }
        t.resume()
        timer = t
        log("captura iniciada \(w)x\(h)")
    }

    func parar() {
        geracao += 1
        timer?.cancel(); timer = nil
        stream?.stopCapture { _ in }
        stream = nil
        if let e = encoder { VTCompressionSessionInvalidate(e) }
        encoder = nil
        ultimo = nil
        pedirChave = true
    }

    private func criarEncoder(_ w: Int, _ h: Int) -> Bool {
        let spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
        var s: VTCompressionSession?
        let r = VTCompressionSessionCreate(allocator: nil, width: Int32(w), height: Int32(h), codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: spec, imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &s)
        guard r == noErr, let s else { log("encoder: erro \(r)"); return false }
        func set(_ k: CFString, _ v: Any) {
            let r = VTSessionSetProperty(s, key: k, value: v as CFTypeRef)
            if r != noErr { log("encoder: \(k) nao aceito (\(r))") }
        }
        set(kVTCompressionPropertyKey_RealTime, true)
        set(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, w * h > 6_000_000) // em 4K, a qualidade maxima nao acompanha 60 quadros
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
        comprimindo = 0
        return true
    }

    /// Resumo desde a ultima chamada, para o registro.
    func resumo() -> String? {
        defer { capturados = 0; comprimidos = 0; bytes = 0; tempo = 0 }
        guard comprimidos > 30 else { return nil }
        return "capturados=\(capturados) comprimidos=\(comprimidos) ms=\(String(format: "%.1f", tempo / Double(comprimidos) * 1000)) kB=\(bytes / 1000) alvo=\(bitrate / 1_000_000)M"
    }

    func mudarBitrate(_ novo: Int) {
        let n = min(max(novo, BITRATE_MIN), limite)
        guard n != bitrate else { return }
        bitrate = n
        if let e = encoder { VTSessionSetProperty(e, key: kVTCompressionPropertyKey_AverageBitRate, value: n as CFNumber) }
    }

    func stream(_ s: SCStream, didOutputSampleBuffer amostra: CMSampleBuffer, of tipo: SCStreamOutputType) {
        if s === stream, tipo == .audio { ouvir(amostra); return }
        guard s === stream, tipo == .screen, let img = CMSampleBufferGetImageBuffer(amostra),
              let info = (CMSampleBufferGetSampleAttachmentsArray(amostra, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let bruto = info[.status] as? Int, SCFrameStatus(rawValue: bruto) == .complete else { return }
        if segurando { return }
        if let telaCerta, CGMainDisplayID() != telaCerta { return }
        ultimo = img
        ultimoEm = ProcessInfo.processInfo.systemUptime
        reforcos = 0
        capturados += 1
        comprimir(img)
    }

    /// Som em PCM 16 bits; silencio nao e enviado. Na economia de dados, vai em 24 kHz mono.
    private func ouvir(_ a: CMSampleBuffer) {
        let n = CMSampleBufferGetNumSamples(a)
        guard n > 0 else { return }
        try? a.withAudioBufferList { lista, _ in
            guard lista.count > 0, let p0 = lista[0].mData?.assumingMemoryBound(to: Float32.self) else { return }
            let intercalado = lista.count == 1 && lista[0].mNumberChannels == 2
            let p1 = lista.count > 1 ? lista[1].mData?.assumingMemoryBound(to: Float32.self) : nil
            func e(_ i: Int) -> Float { intercalado ? p0[i * 2] : p0[i] }
            func d(_ i: Int) -> Float { intercalado ? p0[i * 2 + 1] : (p1 ?? p0)[i] }
            func i16(_ v: Float) -> Int16 { Int16(max(-1, min(1, v)) * 32767) }
            var pcm: [Int16] = []
            let leve = limite <= 6_000_000
            if leve { for i in stride(from: 0, to: n - 1, by: 2) { pcm.append(i16((e(i) + d(i) + e(i + 1) + d(i + 1)) / 4)) } }
            else { pcm.reserveCapacity(n * 2); for i in 0..<n { pcm.append(i16(e(i))); pcm.append(i16(d(i))) } }
            guard pcm.contains(where: { $0 != 0 }) else { return }
            var m = Data(); m.põe(leve ? 24000 : 48000); m.append(leve ? 1 : 2)
            pcm.withUnsafeBytes { m.append(contentsOf: $0) }
            aoOuvir(m)
        }
    }

    func stream(_ s: SCStream, didStopWithError erro: Error) {
        fila.async {
            guard s === self.stream else { return }
            log("captura parou: \(erro.localizedDescription)")
            self.parar()
            let g = self.geracao
            self.fila.asyncAfter(deadline: .now() + 1) { if g == self.geracao { self.iniciar() } }
        }
    }

    /// O quadro e descartado ANTES de comprimir quando a rede esta atrasada: assim a sequencia nunca quebra.
    @discardableResult
    private func comprimir(_ img: CVPixelBuffer) -> Bool {
        // No maximo dois quadros dentro do compressor: fila ali e so atraso.
        guard !escondendo, let e = encoder, comprimindo < 2, podeEnviar() else { return false }
        let opcoes = pedirChave ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        pedirChave = false
        let g = geracao, inicio = ProcessInfo.processInfo.systemUptime
        // O compressor da mais bytes a um quadro que vem depois de uma pausa. Limitar a pausa evita um quadro enorme numa rede fraca.
        relogio = relogio + CMTime(seconds: min(max(inicio - ultimaEntrada, 1.0 / 120), 1.0 / 40), preferredTimescale: 90000)
        ultimaEntrada = inicio
        comprimindo += 1
        let r = VTCompressionSessionEncodeFrame(e, imageBuffer: img, presentationTimeStamp: relogio,
            duration: .invalid, frameProperties: opcoes, infoFlagsOut: nil) { status, _, saida in
            guard status == noErr, let saida, let (chave, dados) = Self.annexB(saida) else {
                self.fila.async { guard g == self.geracao else { return }; self.comprimindo -= 1; self.pedirChave = true; self.aoDesistir() }
                return
            }
            let durou = ProcessInfo.processInfo.systemUptime - inicio
            self.fila.async {
                guard g == self.geracao else { return }
                self.comprimindo -= 1; self.comprimidos += 1; self.bytes += dados.count; self.tempo += durou
                self.aoComprimir(chave, dados)
            }
        }
        if r != noErr { pedirChave = true; comprimindo -= 1; aoDesistir() }
        return r == noErr
    }

    private static func annexB(_ a: CMSampleBuffer) -> (Bool, Data)? {
        guard let bloco = CMSampleBufferGetDataBuffer(a) else { return nil }
        let anexos = CMSampleBufferGetSampleAttachmentsArray(a, createIfNecessary: false) as? [[CFString: Any]]
        let chave = !((anexos?.first?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false)
        let inicio: [UInt8] = [0, 0, 0, 1]
        var out = Data()
        if chave, let f = CMSampleBufferGetFormatDescription(a) {
            var n = 0
            CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: 0, parameterSetPointerOut: nil,
                parameterSetSizeOut: nil, parameterSetCountOut: &n, nalUnitHeaderLengthOut: nil)
            for i in 0..<n {
                var p: UnsafePointer<UInt8>?
                var tam = 0
                CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p,
                    parameterSetSizeOut: &tam, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                if let p { out.append(contentsOf: inicio); out.append(p, count: tam) }
            }
        }
        let total = CMBlockBufferGetDataLength(bloco)
        var b = [UInt8](repeating: 0, count: total)
        guard CMBlockBufferCopyDataBytes(bloco, atOffset: 0, dataLength: total, destination: &b) == noErr else { return nil }
        var i = 0
        while i + 4 <= total {
            let n = Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard n > 0, i + 4 + n <= total else { return nil }
            out.append(contentsOf: inicio)
            out.append(contentsOf: b[(i + 4)..<(i + 4 + n)])
            i += 4 + n
        }
        return (chave, out)
    }
}
