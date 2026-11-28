import AppKit

@main
enum ElegantClipbarApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState?
    private var panel: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = ProcessInfo.processInfo.arguments
        let demo = arguments.contains("--demo")
        let directory: URL
        if let index = arguments.firstIndex(of: "--data-directory"), arguments.indices.contains(index + 1) {
            directory = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        } else if demo {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("ElegantClipbar-Demo-\(UUID().uuidString)")
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ElegantClipbar", isDirectory: true)
        }
        let defaults = demo ? UserDefaults(suiteName: "app.elegantclipbar.demo.\(UUID().uuidString)")! : .standard
        let state = AppState(directory: directory, isDemo: demo, preferences: Preferences(defaults: defaults))
        self.state = state
        let panel = PanelController(state: state)
        self.panel = panel
        if demo {
            seedDemo(state)
            if arguments.contains("--demo-dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
            DispatchQueue.main.async { panel.show() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        state?.stop()
        panel?.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.show()
        return false
    }

    private func seedDemo(_ state: AppState) {
        let examples: [(String, ClipboardKind, String)] = [
            ("项目笔记\n下一步：检查搜索、置顶和键盘选择。", .text, "Notes"),
            ("https://developer.apple.com/swift/", .link, "Safari"),
            ("let clipboard = NSPasteboard.general", .text, "Xcode"),
            ("会议安排\n星期五 15:00 · 产品讨论", .text, "Calendar")
        ]
        var payloads = examples.map { text, kind, source in
            (ClipboardPayload(items: [ClipboardPayloadItem(representations: [
                NSPasteboard.PasteboardType.string.rawValue: Data(text.utf8)
            ])], plainText: text, kind: kind), source)
        }
        let images = [(NSSize(width: 1_280, height: 720), [NSColor.systemTeal, .systemIndigo], "Preview"),
                      (NSSize(width: 360, height: 640), [NSColor.systemOrange, .systemPink], "Photos")]
        for (offset, (size, colors, source)) in images.enumerated() {
            guard let png = demoImage(size: size, colors: colors) else { continue }
            let payload = ClipboardPayload(items: [ClipboardPayloadItem(representations: [
                NSPasteboard.PasteboardType.png.rawValue: png
            ])], plainText: "", kind: .image)
            payloads.insert((payload, source), at: 1 + offset * 2)
        }
        for (payload, source) in payloads {
            state.capture(payload, source: ClipboardSource(name: source, bundleIdentifier: nil))
        }
    }

    private func demoImage(size: NSSize, colors: [NSColor]) -> Data? {
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: colors)?.draw(in: rect, angle: 35)
            NSColor.white.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: rect.width * 0.3, dy: rect.height * 0.3), xRadius: 18, yRadius: 18).fill()
            return true
        }
        return image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
    }
}
