// Blurred picture that Windows shows while it connects.
import AppKit
import CoreImage

enum Backdrop {
    private static let context = CIContext()

    /// Small and heavily blurred: the desktop's colours can be recognised, but nothing can be read.
    static func blur(_ i: CIImage) -> Data? {
        let r = i.extent
        guard r.width > 0, r.height > 0, !r.isInfinite else { return nil }
        let k = 480 / r.width
        let p = i.transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k))
        let frame = CGRect(x: 0, y: 0, width: 480, height: (r.height * k).rounded(.down))
        let b = p.clampedToExtent().applyingGaussianBlur(sigma: 9)
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.35]).cropped(to: frame)
        return context.jpegRepresentation(of: b, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.8])
    }

    /// The wallpaper, for when there is no picture of the desktop yet (the app has just opened).
    /// Off the main thread: opening and blurring the picture depends on the graphics card, and it is just decoration.
    static func wallpaper(_ isReady: @escaping (Data) -> Void) {
        #if TESTING
        if ProcessInfo.processInfo.environment["BACKDROP_STUCK"] != nil { log("backdrop stuck on purpose"); while true { sleep(1) } }
        #endif
        guard let t = NSScreen.main, let u = NSWorkspace.shared.desktopImageURL(for: t) else { return }
        DispatchQueue.global(qos: .utility).async { if let i = CIImage(contentsOf: u), let d = blur(i) { isReady(d) } }
    }
}
