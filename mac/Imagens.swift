// Imagens copiadas: vao e voltam em PNG, pelo mesmo caminho dos arquivos.
import AppKit

enum Imagens {
    /// A imagem copiada, se for isso que a pessoa quis copiar. Planilhas copiam texto e imagem: ai vale o texto.
    /// Navegadores juntam o endereco da imagem: ai vale a imagem.
    static func copiada(em pb: NSPasteboard) -> Data? {
        guard let tipo = pb.availableType(from: [.png, .tiff]) else { return nil }
        if let t = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            guard !t.contains(where: \.isWhitespace), ["http://", "https://", "data:", "blob:"].contains(where: { t.hasPrefix($0) }) else { return nil }
        }
        return pb.data(forType: tipo)
    }

    static func png(_ d: Data) -> Data? {
        if d.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return d }
        return NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:])
    }
    static func tiff(_ png: Data) -> Data? { NSBitmapImageRep(data: png)?.tiffRepresentation(using: .lzw, factor: 0) }

    /// Nos dois formatos: alguns programas do Mac so colam TIFF.
    static func colocar(_ png: Data, _ tiff: Data?, em pb: NSPasteboard) {
        let i = NSPasteboardItem()
        i.setData(png, forType: .png)
        if let tiff { i.setData(tiff, forType: .tiff) }
        pb.clearContents()
        pb.writeObjects([i])
    }
}
