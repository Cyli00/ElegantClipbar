import Foundation
import ImageIO

enum ClipboardKind: String, Codable, CaseIterable {
    case text
    case link
    case richText
    case image
    case file
}

struct ClipboardPayloadItem: Codable, Equatable {
    var representations: [String: Data]
}

struct ClipboardPayload: Codable, Equatable {
    static let maximumByteCount = 50 * 1_024 * 1_024

    var items: [ClipboardPayloadItem]
    var plainText: String
    var kind: ClipboardKind

    func imageThumbnail(fitting pixelBox: CGSize) -> CGImage? {
        for item in items {
            for type in ["public.png", "public.tiff"] {
                guard let data = item.representations[type],
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let thumbnail = Self.thumbnail(of: source, fitting: pixelBox) else { continue }
                return thumbnail
            }
        }
        return nil
    }

    private static func thumbnail(of source: CGImageSource, fitting pixelBox: CGSize) -> CGImage? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? pixelBox.width
        var height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? pixelBox.height
        if let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue, orientation >= 5 {
            swap(&width, &height)
        }
        guard width > 0, height > 0 else { return nil }
        let scale = min(pixelBox.width / width, pixelBox.height / height, 1)
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int((max(width, height) * scale).rounded(.up)))
        ] as CFDictionary)
    }
}

struct ClipboardSource: Codable, Equatable {
    var name: String
    var bundleIdentifier: String?
}

struct ClipboardRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: ClipboardKind
    var preview: String
    var source: ClipboardSource?
    var createdAt: Date
    var lastCopiedAt: Date
    var isPinned: Bool
    var byteCount: Int
}
