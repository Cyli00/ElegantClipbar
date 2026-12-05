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
        let width = 72
        let height = 72
        let count = width * height
        var pixels = [UInt8](repeating: 0, count: count * 4)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = buffer.bindMemory(to: UInt8.self)

            var visited = [Bool](repeating: false, count: count)
            var queue = [Int]()
            queue.reserveCapacity(count)
            var largest: [Int] = []

            for seed in 0..<count where bytes[seed * 4 + 3] < 128 && !visited[seed] {
                queue.removeAll(keepingCapacity: true)
                queue.append(seed)
                visited[seed] = true
                var cursor = 0
                var touchesEdge = false
                while cursor < queue.count {
                    let index = queue[cursor]
                    cursor += 1
                    let x = index % width
                    let y = index / width
                    if x == 0 || x == width - 1 || y == 0 || y == height - 1 { touchesEdge = true }
                    if x > 0 {
                        let next = index - 1
                        if bytes[next * 4 + 3] < 128 && !visited[next] { visited[next] = true; queue.append(next) }
                    }
                    if x < width - 1 {
                        let next = index + 1
                        if bytes[next * 4 + 3] < 128 && !visited[next] { visited[next] = true; queue.append(next) }
                    }
                    if y > 0 {
                        let next = index - width
                        if bytes[next * 4 + 3] < 128 && !visited[next] { visited[next] = true; queue.append(next) }
                    }
                    if y < height - 1 {
                        let next = index + width
                        if bytes[next * 4 + 3] < 128 && !visited[next] { visited[next] = true; queue.append(next) }
                    }
                }
                if !touchesEdge && queue.count > largest.count { largest = queue }
            }

            guard !largest.isEmpty else { return nil }
            var isFrontSheet = [Bool](repeating: false, count: count)
            for index in largest { isFrontSheet[index] = true }

            var outside = [Bool](repeating: false, count: count)
            queue.removeAll(keepingCapacity: true)
            for x in 0..<width {
                let top = x
                let bottom = count - width + x
                if !isFrontSheet[top] && !outside[top] { outside[top] = true; queue.append(top) }
                if !isFrontSheet[bottom] && !outside[bottom] { outside[bottom] = true; queue.append(bottom) }
            }
            for y in 1..<(height - 1) {
                let left = y * width
                let right = left + width - 1
                if !isFrontSheet[left] && !outside[left] { outside[left] = true; queue.append(left) }
                if !isFrontSheet[right] && !outside[right] { outside[right] = true; queue.append(right) }
            }
            var cursor = 0
            while cursor < queue.count {
                let index = queue[cursor]
                cursor += 1
                let x = index % width
                let y = index / width
                if x > 0 {
                    let next = index - 1
                    if !isFrontSheet[next] && !outside[next] { outside[next] = true; queue.append(next) }
                }
                if x < width - 1 {
                    let next = index + 1
                    if !isFrontSheet[next] && !outside[next] { outside[next] = true; queue.append(next) }
                }
                if y > 0 {
                    let next = index - width
                    if !isFrontSheet[next] && !outside[next] { outside[next] = true; queue.append(next) }
                }
                if y < height - 1 {
                    let next = index + width
                    if !isFrontSheet[next] && !outside[next] { outside[next] = true; queue.append(next) }
                }
            }

            for index in 0..<count where !outside[index] {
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
