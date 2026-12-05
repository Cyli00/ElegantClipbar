import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ElegantClipbar

@Suite("History image thumbnails")
struct ImageThumbnailTests {
    private func imageData(width: Int, height: Int, type: UTType) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func payload(_ type: UTType, _ data: Data) -> ClipboardPayload {
        ClipboardPayload(items: [ClipboardPayloadItem(representations: [type.identifier: data])], plainText: "", kind: .image)
    }

    @Test func testThumbnailFitsBoxAndKeepsAspectRatio() throws {
        let image = payload(.png, try imageData(width: 1_200, height: 300, type: .png))
        let thumbnail = try #require(image.imageThumbnail(fitting: CGSize(width: 544, height: 96)))
        #expect(thumbnail.height == 96)
        #expect(abs(thumbnail.width - 384) <= 1)
    }

    @Test func testSmallImageIsNotUpscaled() throws {
        let image = payload(.png, try imageData(width: 40, height: 20, type: .png))
        let thumbnail = try #require(image.imageThumbnail(fitting: CGSize(width: 544, height: 96)))
        #expect(thumbnail.width == 40 && thumbnail.height == 20)
    }

    @Test func testTIFFRendersAndNonImagesDoNot() throws {
        let tiff = payload(.tiff, try imageData(width: 300, height: 600, type: .tiff))
        let thumbnail = try #require(tiff.imageThumbnail(fitting: CGSize(width: 544, height: 96)))
        #expect(thumbnail.height == 96 && thumbnail.width == 48)
        #expect(payload(.png, Data("not an image".utf8)).imageThumbnail(fitting: CGSize(width: 544, height: 96)) == nil)
        let text = ClipboardPayload(items: [ClipboardPayloadItem(representations: ["public.utf8-plain-text": Data("hi".utf8)])],
                                    plainText: "hi", kind: .text)
        #expect(text.imageThumbnail(fitting: CGSize(width: 544, height: 96)) == nil)
    }

    @Test @MainActor func testCapturedImageGetsCachedRowThumbnail() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ElegantClipbarTests-\(UUID().uuidString)")
        let suite = "app.elegantclipbar.tests.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        let state = AppState(directory: directory, isDemo: true, preferences: Preferences(defaults: try #require(UserDefaults(suiteName: suite))))
        state.capture(payload(.png, try imageData(width: 1_280, height: 720, type: .png)), source: nil)
        state.capture(ClipboardPayload(items: [ClipboardPayloadItem(representations: ["public.utf8-plain-text": Data("note".utf8)])],
                                       plainText: "note", kind: .text), source: nil)
        for _ in 0..<300 where state.records.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let image = try #require(state.records.first { $0.kind == .image })
        let text = try #require(state.records.first { $0.kind == .text })

        let thumbnail = try #require(await state.loadThumbnail(for: image))
        #expect(thumbnail.size.height <= PanelStyle.thumbnailSize.height)
        #expect(thumbnail.size.width <= PanelStyle.thumbnailSize.width)
        #expect(state.cachedThumbnail(for: image) === thumbnail)
        #expect(await state.loadThumbnail(for: text) == nil)
        state.delete(image)
        #expect(state.cachedThumbnail(for: image) == nil)
        state.stop()
    }

    @Test @MainActor func testHiddenPanelDefersReloadUntilShown() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ElegantClipbarTests-\(UUID().uuidString)")
        let suite = "app.elegantclipbar.tests.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        let state = AppState(directory: directory, isDemo: true, preferences: Preferences(defaults: try #require(UserDefaults(suiteName: suite))))
        defer { state.stop() }
        for _ in 0..<200 where state.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        state.setPanelVisible(false)

        state.capture(ClipboardPayload(items: [ClipboardPayloadItem(representations: ["public.utf8-plain-text": Data("background".utf8)])],
                                       plainText: "background", kind: .text), source: nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(state.records.isEmpty)

        state.setPanelVisible(true)
        for _ in 0..<200 where state.records.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(state.records.count == 1)
    }

    @Test @MainActor func testBrandAndStatusIconsLoadAndDeriveFilledVariant() throws {
        let brand = try #require(BrandIcon.image)
        #expect(brand.size.width > 0 && brand.size.height > 0)
        let paused = try #require(BrandIcon.statusImage(isPaused: true))
        let recording = try #require(BrandIcon.statusImage(isPaused: false))
        #expect(paused.isTemplate && recording.isTemplate)
        #expect(paused !== recording)
    }
}
