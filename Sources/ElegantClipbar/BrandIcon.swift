import AppKit

@MainActor
enum BrandIcon {
    static let image: NSImage? = {
        loadImage(named: "BrandIcon")
    }()

    private static let pausedImage: NSImage? = {
        guard let image = loadImage(named: "StatusIconTemplate") else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "ElegantClipbar"
        return image
    }()

    private static let recordingImage: NSImage? = {
        guard let source = pausedImage else { return nil }
        return fillingPaper(in: source) ?? source
    }()

    static func statusImage(isPaused: Bool) -> NSImage? {
        isPaused ? pausedImage : recordingImage
    }

    private static func fillingPaper(in source: NSImage) -> NSImage? {
        guard let original = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = 144
        let height = 144
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = buffer.bindMemory(to: UInt8.self)
            let count = width * height
            let transparent = (0..<count).map { bytes[$0 * 4 + 3] < 128 }

            func neighbors(of index: Int) -> [Int] {
                var result: [Int] = []
                if index % width > 0 { result.append(index - 1) }
                if index % width < width - 1 { result.append(index + 1) }
                if index >= width { result.append(index - width) }
                if index < count - width { result.append(index + width) }
                return result
            }

            func largestEnclosedTransparentRegion() -> [Int] {
                var visited = [Bool](repeating: false, count: count)
                var largest: [Int] = []
                for seed in 0..<count where transparent[seed] && !visited[seed] {
                    var region = [seed]
                    var cursor = 0
                    var touchesEdge = false
                    visited[seed] = true
                    while cursor < region.count {
                        let index = region[cursor]
                        cursor += 1
                        let adjacent = neighbors(of: index)
                        if adjacent.count < 4 { touchesEdge = true }
                        for next in adjacent where transparent[next] && !visited[next] {
                            visited[next] = true
                            region.append(next)
                        }
                    }
                    if !touchesEdge && region.count > largest.count { largest = region }
                }
                return largest
            }

            func reachableFromEdges(avoiding barrier: [Bool]) -> [Bool] {
                var reached = [Bool](repeating: false, count: count)
                var queue = (0..<count).filter { $0 < width || $0 >= count - width || $0 % width == 0 || $0 % width == width - 1 }
                for index in queue { reached[index] = true }
                var cursor = 0
                while cursor < queue.count {
                    let index = queue[cursor]
                    cursor += 1
                    for next in neighbors(of: index) where !barrier[next] && !reached[next] {
                        reached[next] = true
                        queue.append(next)
                    }
                }
                return reached
            }

            let frontSheet = largestEnclosedTransparentRegion()
            guard !frontSheet.isEmpty else { return nil }
            var isFrontSheet = [Bool](repeating: false, count: count)
            for index in frontSheet { isFrontSheet[index] = true }
            let outsideFrontSheet = reachableFromEdges(avoiding: isFrontSheet)
            for index in 0..<count where !outsideFrontSheet[index] {
                bytes[index * 4] = 0
                bytes[index * 4 + 1] = 0
                bytes[index * 4 + 2] = 0
                bytes[index * 4 + 3] = 255 - bytes[index * 4 + 3]
            }
            guard let filled = context.makeImage() else { return nil }
            let image = NSImage(cgImage: filled, size: source.size)
            image.isTemplate = true
            image.accessibilityDescription = source.accessibilityDescription
            return image
        }
    }

    private static func loadImage(named name: String) -> NSImage? {
        let url = Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.module.url(forResource: name, withExtension: "png")
        return url.flatMap { NSImage(contentsOf: $0) }
    }
}
