// Imagem desfocada que o Windows mostra enquanto conecta.
import AppKit
import CoreImage

enum Fundo {
    private static let contexto = CIContext()

    /// Pequena e bem desfocada: da para reconhecer as cores da mesa, e nao para ler nada.
    static func desfocar(_ i: CIImage) -> Data? {
        let r = i.extent
        guard r.width > 0, r.height > 0, !r.isInfinite else { return nil }
        let k = 480 / r.width
        let p = i.transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k))
        let quadro = CGRect(x: 0, y: 0, width: 480, height: (r.height * k).rounded(.down))
        let b = p.clampedToExtent().applyingGaussianBlur(sigma: 9)
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.35]).cropped(to: quadro)
        return contexto.jpegRepresentation(of: b, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.8])
    }

    /// O papel de parede, para quando ainda nao ha imagem da mesa (o app acabou de abrir).
    static func papelDeParede() -> Data? {
        guard let t = NSScreen.main, let u = NSWorkspace.shared.desktopImageURL(for: t), let i = CIImage(contentsOf: u) else { return nil }
        return desfocar(i)
    }
}
