import AppKit

@MainActor
final class ClipboardMonitor {
    static let maximumCaptureBytes = ClipboardPayload.maximumByteCount
    static let supportedTypes: Set<NSPasteboard.PasteboardType> = [
        .string, .html, .rtf, .png, .tiff, .fileURL, .URL,
        NSPasteboard.PasteboardType("public.url-name"),
        NSPasteboard.PasteboardType("public.utf16-plain-text"),
        NSPasteboard.PasteboardType("public.utf16-external-plain-text")
    ]

    var excludedBundleIdentifiers: Set<String> = []
    var isPaused = false {
        didSet {
            guard oldValue != isPaused else { return }
            if isPaused {
                suspendTimer()
            } else {
                ignoreCurrentChange()
                if isRunning && !isSystemAsleep {
                    resetPollingCadence()
                }
            }
        }
    }

    private static let activeInterval: TimeInterval = 0.5
    private static let activeTolerance: TimeInterval = 0.15
    private static let idleInterval: TimeInterval = 1.0
    private static let idleTolerance: TimeInterval = 0.3
    private static let deepIdleInterval: TimeInterval = 2.0
    private static let deepIdleTolerance: TimeInterval = 0.6

    private static let scriptStyleRegex = try! NSRegularExpression(pattern: "<(script|style)\\b[^>]*>.*?</\\1\\s*>", options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let blockBreakRegex = try! NSRegularExpression(pattern: "<(?:br\\s*/?|/p|/div|/li|/tr|/h[1-6])\\s*>", options: [.caseInsensitive])
    private static let htmlTagRegex = try! NSRegularExpression(pattern: "<[^>]+>")

    private let pasteboard: NSPasteboard
    private let onCapture: (ClipboardPayload, ClipboardSource?) -> Void
    private let sourceProvider: () -> ClipboardSource?
    private var lastChangeCount: Int
    private var timer: Timer?
    private var currentInterval: TimeInterval = 0
    private var lastActivityTime: ContinuousClock.Instant = .now
    private var isRunning = false
    private var isSystemAsleep = false
    private var workspaceObservers: [NSObjectProtocol] = []

    init(
        pasteboard: NSPasteboard = .general,
        sourceProvider: @escaping () -> ClipboardSource? = {
            guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
            return ClipboardSource(name: app.localizedName ?? "", bundleIdentifier: app.bundleIdentifier)
        },
        onCapture: @escaping (ClipboardPayload, ClipboardSource?) -> Void
    ) {
        self.pasteboard = pasteboard
        self.sourceProvider = sourceProvider
        self.onCapture = onCapture
        lastChangeCount = pasteboard.changeCount
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastChangeCount = pasteboard.changeCount
        let center = NSWorkspace.shared.notificationCenter
        var observers: [NSObjectProtocol] = [
            center.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let source = ClipboardSource(name: app.localizedName ?? "", bundleIdentifier: app.bundleIdentifier)
                MainActor.assumeIsolated {
                    self?.noteActivity()
                    self?.poll(departingSource: source)
                }
            }
        ]
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setSystemAsleep(true) }
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setSystemAsleep(false) }
            })
        }
        workspaceObservers = observers
        if !isPaused && !isSystemAsleep {
            resetPollingCadence()
        }
    }

    func stop() {
        isRunning = false
        suspendTimer()
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { center.removeObserver(observer) }
        workspaceObservers.removeAll()
    }

    deinit {
        timer?.invalidate()
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { center.removeObserver(observer) }
    }

    private func setSystemAsleep(_ asleep: Bool) {
        guard isSystemAsleep != asleep else { return }
        isSystemAsleep = asleep
        if asleep {
            suspendTimer()
        } else if isRunning && !isPaused {
            resetPollingCadence()
            poll()
        }
    }

    private func noteActivity() {
        lastActivityTime = .now
        if isRunning && !isPaused && !isSystemAsleep && currentInterval != Self.activeInterval {
            scheduleTimer(interval: Self.activeInterval, tolerance: Self.activeTolerance)
        }
    }

    private func resetPollingCadence() {
        lastActivityTime = .now
        scheduleTimer(interval: Self.activeInterval, tolerance: Self.activeTolerance)
    }

    private func updatePollingCadenceIfNeeded() {
        guard isRunning, !isPaused, !isSystemAsleep else { return }
        let idle = lastActivityTime.duration(to: .now)
        if idle >= .seconds(60) {
            if currentInterval != Self.deepIdleInterval {
                scheduleTimer(interval: Self.deepIdleInterval, tolerance: Self.deepIdleTolerance)
            }
        } else if idle >= .seconds(10) {
            if currentInterval != Self.idleInterval {
                scheduleTimer(interval: Self.idleInterval, tolerance: Self.idleTolerance)
            }
        }
    }

    private func scheduleTimer(interval: TimeInterval, tolerance: TimeInterval) {
        timer?.invalidate()
        currentInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.poll()
                self.updatePollingCadenceIfNeeded()
            }
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func suspendTimer() {
        timer?.invalidate()
        timer = nil
        currentInterval = 0
    }

    func ignoreCurrentChange() {
        lastChangeCount = pasteboard.changeCount
    }

    func poll() {
        poll(departingSource: nil)
    }

    func poll(departingSource: ClipboardSource?) {
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount
        noteActivity()
        guard !isPaused else { return }
        let source = departingSource ?? sourceProvider()
        if let identifier = source?.bundleIdentifier, excludedBundleIdentifiers.contains(identifier) { return }
        guard let rawItems = pasteboard.pasteboardItems, !rawItems.isEmpty else { return }
        if let boardTypes = pasteboard.types, boardTypes.contains(where: Self.isPrivateType) { return }
        for rawItem in rawItems where rawItem.types.contains(where: Self.isPrivateType) { return }

        var byteCount = 0
        var items: [ClipboardPayloadItem] = []
        items.reserveCapacity(rawItems.count)
        var searchText: [String] = []
        var capturedTypes: Set<NSPasteboard.PasteboardType> = []
        for rawItem in rawItems {
            var representations: [String: Data] = [:]
            var hasDeferredTIFF = false
            for type in rawItem.types where Self.supportedTypes.contains(type) {
                if type == .tiff {
                    hasDeferredTIFF = true
                    continue
                }
                guard let data = rawItem.data(forType: type) else { continue }
                guard data.count <= Self.maximumCaptureBytes - byteCount else { return }
                byteCount += data.count
                representations[type.rawValue] = data
                capturedTypes.insert(type)
            }
            // Skip redundant uncompressed TIFF when PNG is already captured for the same item.
            if hasDeferredTIFF, representations[NSPasteboard.PasteboardType.png.rawValue] == nil,
               let data = rawItem.data(forType: .tiff) {
                guard data.count <= Self.maximumCaptureBytes - byteCount else { return }
                byteCount += data.count
                representations[NSPasteboard.PasteboardType.tiff.rawValue] = data
                capturedTypes.insert(.tiff)
            }
            guard !representations.isEmpty else { continue }
            items.append(ClipboardPayloadItem(representations: representations))
            if let text = Self.searchableText(representations), !text.isEmpty { searchText.append(text) }
        }
        // Lazy pasteboard providers can replace the contents while supplying data.
        guard !items.isEmpty, byteCount > 0, pasteboard.changeCount == changeCount else { return }
        let joinedText = searchText.joined(separator: "\n")
        let kind: ClipboardKind
        if capturedTypes.contains(.fileURL) { kind = .file }
        else if capturedTypes.contains(.png) || capturedTypes.contains(.tiff) { kind = .image }
        else if capturedTypes.contains(.html) || capturedTypes.contains(.rtf) { kind = .richText }
        else if capturedTypes.contains(.URL) || Self.isWebURL(joinedText) { kind = .link }
        else { kind = .text }
        onCapture(ClipboardPayload(items: items, plainText: joinedText, kind: kind), source)
    }

    private static func isPrivateType(_ type: NSPasteboard.PasteboardType) -> Bool {
        let name = type.rawValue
        return name.caseInsensitiveCompare("org.nspasteboard.concealedtype") == .orderedSame
            || name.caseInsensitiveCompare("org.nspasteboard.transienttype") == .orderedSame
            || name.caseInsensitiveCompare("org.nspasteboard.autogeneratedtype") == .orderedSame
            || name.caseInsensitiveCompare("de.petermaurer.transientpasteboardtype") == .orderedSame
            || name.range(of: "com.agilebits.onepassword", options: [.caseInsensitive, .anchored]) != nil
            || name.range(of: "com.1password.", options: [.caseInsensitive, .anchored]) != nil
    }

    private static func searchableText(_ representations: [String: Data]) -> String? {
        if let data = representations[NSPasteboard.PasteboardType.fileURL.rawValue],
           let value = String(data: data, encoding: .utf8), let url = URL(string: value), url.isFileURL {
            return url.path
        }
        if let data = representations[NSPasteboard.PasteboardType.string.rawValue],
           let text = String(data: data, encoding: .utf8), !text.isEmpty { return text }
        for type in ["public.utf16-plain-text", "public.utf16-external-plain-text"] {
            if let data = representations[type], let text = String(data: data, encoding: .utf16), !text.isEmpty { return text }
        }
        if let data = representations[NSPasteboard.PasteboardType.rtf.rawValue],
           let text = NSAttributedString(rtf: data, documentAttributes: nil)?.string, !text.isEmpty { return text }
        if let data = representations[NSPasteboard.PasteboardType.html.rawValue],
           let html = String(data: data, encoding: .utf8) {
            // NSAttributedString(html:) can fetch remote resources and block the main thread.
            let mutable = NSMutableString(string: html)
            let range = { NSRange(location: 0, length: mutable.length) }
            scriptStyleRegex.replaceMatches(in: mutable, range: range(), withTemplate: " ")
            blockBreakRegex.replaceMatches(in: mutable, range: range(), withTemplate: "\n")
            htmlTagRegex.replaceMatches(in: mutable, range: range(), withTemplate: "")
            return (mutable as String)
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let data = representations[NSPasteboard.PasteboardType.URL.rawValue] { return String(data: data, encoding: .utf8) }
        return nil
    }

    private static func isWebURL(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { return false }
        return scheme == "https" || scheme == "http"
    }
}
