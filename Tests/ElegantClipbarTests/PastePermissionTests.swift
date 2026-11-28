import AppKit
import Testing
@testable import ElegantClipbar

@MainActor
@Suite("Paste permission requests")
struct PastePermissionTests {
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func testFirstPasteWithoutPermissionPromptsOnceAndConfirmsGrant() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("ElegantClipbar.tests.\(UUID().uuidString)"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ElegantClipbarTests-\(UUID().uuidString)")
        let suite = "app.elegantclipbar.tests.\(UUID().uuidString)"
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        var trusted = false
        var prompts = 0
        let service = PasteService(pasteboard: board, accessibility: AccessibilityAccess(isTrusted: { trusted }, requestTrust: { prompts += 1 }))
        let state = AppState(directory: directory, isDemo: true,
                             preferences: Preferences(defaults: try #require(UserDefaults(suiteName: suite))), pasteService: service)
        defer { state.stop() }
        state.capture(ClipboardPayload(items: [ClipboardPayloadItem(representations: [
            NSPasteboard.PasteboardType.string.rawValue: Data("note".utf8)
        ])], plainText: "note", kind: .text), source: nil)
        try await waitUntil { !state.isLoading && state.records.count == 1 }
        let record = try #require(state.records.first)

        state.paste(record)
        try await waitUntil { !state.isPasting }
        #expect(prompts == 1)
        #expect(state.needsAccessibility)
        #expect(board.string(forType: .string) == "note")

        state.paste(record)
        try await waitUntil { !state.isPasting }
        #expect(prompts == 1)
        #expect(state.needsAccessibility)

        trusted = true
        try await waitUntil { !state.needsAccessibility }
        #expect(!state.needsAccessibility)
        #expect(state.status != nil && !state.statusIsError)
    }
}
