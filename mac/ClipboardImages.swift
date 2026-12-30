// Copied pictures: they travel both ways as PNG, by the same path as files.
import AppKit

enum ClipboardImages {
    /// The copied picture, if that is what the person meant to copy. Spreadsheets copy text and picture: then the text wins.
    /// Browsers add the picture's address: then the picture wins.
    static func copied(on pb: NSPasteboard) -> Data? {
        guard let kind = pb.availableType(from: [.png, .tiff]) else { return nil }
        if let t = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            guard !t.contains(where: \.isWhitespace), ["http://", "https://", "data:", "blob:"].contains(where: { t.hasPrefix($0) }) else { return nil }
        }
        return pb.data(forType: kind)
    }

    static func png(_ d: Data) -> Data? {
        if d.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return d }
        return NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:])
    }
    static func tiff(_ png: Data) -> Data? { NSBitmapImageRep(data: png)?.tiffRepresentation(using: .lzw, factor: 0) }

    /// In both formats: some Mac programs only paste TIFF.
    static func place(_ png: Data, _ tiff: Data?, on pb: NSPasteboard) {
        let i = NSPasteboardItem()
        i.setData(png, forType: .png)
        if let tiff { i.setData(tiff, forType: .tiff) }
        pb.clearContents()
        pb.writeObjects([i])
    }
}
