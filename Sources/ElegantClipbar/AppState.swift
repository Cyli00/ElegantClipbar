import AppKit
import Combine
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppState: ObservableObject {
    enum Page { case history, settings, preview }
    enum StatusAction { case retryStorage, installUpdate }

    let preferences: Preferences
    let directory: URL
    let isDemo: Bool
    let pasteService: PasteService
    let currentVersion = AppVersion.current
    private let updateService = UpdateService()
    private var updateTask: Task<Void, Never>?
    private var initialUpdateTask: Task<Void, Never>?
    private var searchDebounceTask: Task<Void, Never>?
    private let io = DispatchQueue(label: "app.elegantclipbar.storage", qos: .userInitiated)
    private var store: ClipboardStore?
    private var subscriptions = Set<AnyCancellable>()
    private let requestGate = RequestGate()
    private var visibleLimit = 100
    private var maintenanceTimer: Timer?
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var isPanelVisible = true
    private var needsReload = true
    private var hasLoadedOnce = false
    private let thumbnailRenderer = ThumbnailRenderer()
    private let thumbnails: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.totalCostLimit = 8 * 1_024 * 1_024
        return cache
    }()
    private var inFlightThumbnails: [UUID: Task<CGImage?, Never>] = [:]
    private var unrenderableThumbnails = Set<UUID>()
    private var promptedForAccessibility = false
    private var accessibilityGrantWatch: Task<Void, Never>?
    private static let accessibilityGrantCheckInterval = Duration.seconds(1)
    private static let accessibilityGrantCheckLimit = 300

    @Published var page: Page = .history
    @Published var records: [ClipboardRecord] = []
    @Published var totalCount = 0
    @Published var selectedID: UUID?
    @Published var query = ""
    @Published var isLoading = false
    @Published var isPasting = false
    @Published var isPaused = false { didSet { monitor.isPaused = isPaused } }
    @Published var status: String?
    @Published var statusIsError = false
    @Published var statusAction: StatusAction?
    @Published var needsAccessibility = false
    @Published var hasAccessibilityPermission = false
    @Published var availableUpdate: UpdateRelease?
    @Published var isCheckingForUpdates = false
    @Published var isInstallingUpdate = false
    @Published var previewRecord: ClipboardRecord?
    @Published var previewPayload: ClipboardPayload?
    @Published var pendingDeletion: ClipboardRecord?
    @Published var isRecordingShortcut = false
    @Published var loginEnabled = false
    @Published var backupBusy = false

    var targetApplication: NSRunningApplication?
    var hidePanel: (() -> Void)?
    var restorePanel: (() -> Void)?
    var requestQuit: (() -> Void)?
    var setModalPresented: ((Bool) -> Void)?
    var registerShortcut: ((GlobalHotKey.Shortcut) throws -> Void)?
    var suspendShortcut: (() -> Void)?

    lazy var monitor = ClipboardMonitor { [weak self] payload, source in
        self?.capture(payload, source: source)
    }

    init(directory: URL, isDemo: Bool, preferences: Preferences, pasteService: PasteService? = nil) {
        self.directory = directory
        self.isDemo = isDemo
        self.preferences = preferences
        self.pasteService = pasteService ?? PasteService()
        self.hasAccessibilityPermission = self.pasteService.hasAccessibilityPermission
        do { store = try ClipboardStore(directory: directory) }
        catch { report(error) }
        preferences.$excludedApps.sink { [weak self] apps in
            self?.monitor.excludedBundleIdentifiers = Set(apps.map(\.id))
        }.store(in: &subscriptions)
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.thumbnails.removeAllObjects() }
        }
        pressure.resume()
        memoryPressureSource = pressure
        if !isDemo {
            loginEnabled = SMAppService.mainApp.status == .enabled
            monitor.start()
            // Coalesce hourly pruning and due-update checks into one high-tolerance timer.
            let timer = Timer(timeInterval: 3_600, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pruneHistory(reloadOnlyIfRemoved: true)
                    self?.checkForUpdatesIfDue()
                }
            }
            timer.tolerance = 600
            RunLoop.main.add(timer, forMode: .common)
            maintenanceTimer = timer
            initialUpdateTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15), tolerance: .seconds(5))
                guard !Task.isCancelled else { return }
                self?.checkForUpdatesIfDue()
            }
        }
        pruneHistory(reloadOnlyIfRemoved: false)
    }

    func stop() {
        monitor.stop()
        maintenanceTimer?.invalidate()
        maintenanceTimer = nil
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        searchDebounceTask?.cancel()
        accessibilityGrantWatch?.cancel()
        initialUpdateTask?.cancel()
        updateTask?.cancel()
        for task in inFlightThumbnails.values { task.cancel() }
        inFlightThumbnails.removeAll()
        thumbnails.removeAllObjects()
    }

    func setPanelVisible(_ visible: Bool) {
        isPanelVisible = visible
        if visible {
            refreshAccessibilityStatus()
            if needsReload || !hasLoadedOnce {
                reload()
            }
        } else {
            searchDebounceTask?.cancel()
        }
    }

    func refreshAccessibilityStatus() {
        let granted = pasteService.hasAccessibilityPermission
        if hasAccessibilityPermission != granted {
            hasAccessibilityPermission = granted
        }
        if granted && needsAccessibility {
            needsAccessibility = false
        }
    }

    var selectedRecord: ClipboardRecord? { records.first { $0.id == selectedID } }

    func report(_ text: String, isError: Bool = false, action: StatusAction? = nil) {
        status = text
        statusIsError = isError
        statusAction = action
    }

    func report(_ error: Error) {
        report(error.localizedDescription, isError: true, action: error is ClipboardStoreError ? .retryStorage : nil)
    }

    func checkForUpdatesIfDue() {
        guard preferences.checksForUpdates,
              UpdateSchedule.isDue(lastCheck: preferences.lastUpdateCheck, now: Date(),
                                   intervalDays: preferences.updateCheckIntervalDays) else { return }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool) {
        guard let currentVersion, updateTask == nil else { return }
        isCheckingForUpdates = true
        updateTask = Task {
            defer {
                isCheckingForUpdates = false
                updateTask = nil
            }
            do {
                let release = try await updateService.latestRelease()
                preferences.lastUpdateCheck = Date()
                if release.version > currentVersion {
                    availableUpdate = release
                    report(L10n.text("发现新版本 \(release.version)。", "Version \(release.version) is available."), action: .installUpdate)
                } else {
                    availableUpdate = nil
                    if userInitiated { report(L10n.text("已是最新版本。", "ElegantClipbar is up to date.")) }
                }
            } catch {
                if userInitiated && !Task.isCancelled { report(error) }
            }
        }
    }

    func installUpdate() {
        guard let release = availableUpdate, updateTask == nil, !isDemo else { return }
        guard let appURL = UpdateService.installableBundleURL(Bundle.main.bundleURL),
              let bundleIdentifier = Bundle.main.bundleIdentifier else {
            NSWorkspace.shared.open(release.pageURL)
            report(L10n.text("当前位置无法自动更新，已打开下载页面。", "This copy can't update itself here. The download page is open."))
            return
        }
        isInstallingUpdate = true
        report(L10n.text("正在下载并安装 \(release.version)…", "Downloading and installing \(release.version)…"))
        updateTask = Task {
            defer {
                isInstallingUpdate = false
                updateTask = nil
            }
            do {
                try await updateService.install(release, replacing: appURL, bundleIdentifier: bundleIdentifier)
            } catch {
                report(L10n.text("更新失败：", "Update failed: ") + error.localizedDescription, isError: true, action: .installUpdate)
                return
            }
            do {
                try UpdateService.relaunch(appURL, afterExitOf: ProcessInfo.processInfo.processIdentifier)
                NSApp.terminate(nil)
            } catch {
                report(L10n.text("已安装 \(release.version)，请退出后重新打开。", "Installed \(release.version). Quit and reopen ElegantClipbar."))
            }
        }
    }

    func scheduleSearchReload() {
        searchDebounceTask?.cancel()
        if query.isEmpty {
            reload(resetLimit: true)
            return
        }
        searchDebounceTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(90), tolerance: .milliseconds(20)) }
            catch { return }
            self?.reload(resetLimit: true)
        }
    }

    func reload(resetLimit: Bool = false) {
        if resetLimit { visibleLimit = 100 }
        let token = requestGate.next()
        let search = query
        let limit = visibleLimit
        needsReload = false
        isLoading = true
        performIfCurrent(token: token, { store in
            try store.page(query: search, limit: limit)
        }) { [weak self] result in
            guard let self, self.requestGate.isCurrent(token) else { return }
            self.isLoading = false
            self.hasLoadedOnce = true
            switch result {
            case .success(let value):
                self.records = value.records
                self.totalCount = value.totalCount
                if !self.records.contains(where: { $0.id == self.selectedID }) {
                    self.selectedID = self.records.first?.id
                }
            case .failure(let error): self.report(error)
            }
        }
    }

    func loadMore() {
        guard !isLoading, records.count < totalCount else { return }
        visibleLimit += 100
        reload()
    }

    func moveSelection(_ delta: Int) {
        guard !records.isEmpty else { return }
        let current = records.firstIndex { $0.id == selectedID } ?? 0
        selectedID = records[min(max(current + delta, 0), records.count - 1)].id
    }

    func capture(_ payload: ClipboardPayload, source: ClipboardSource?) {
        let count = preferences.maxCount
        let days = preferences.maxAgeDays
        perform({ store in
            let record = try store.record(payload: payload, source: source)
            try store.prune(maxCount: count, maxAgeDays: days)
            return record
        }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let record):
                SoundService.record(isEnabled: self.preferences.recordSound)
                if self.isPanelVisible {
                    if record.kind == .image { Task { _ = await self.loadThumbnail(for: record) } }
                    self.reload()
                } else {
                    self.needsReload = true
                }
            case .failure(let error): self.report(error)
            }
        }
    }

    func pruneHistory(reloadOnlyIfRemoved: Bool = false) {
        let count = preferences.maxCount
        let days = preferences.maxAgeDays
        perform({ try $0.prune(maxCount: count, maxAgeDays: days) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let removed):
                if !reloadOnlyIfRemoved || removed > 0 {
                    if self.isPanelVisible { self.reload() }
                    else { self.needsReload = true }
                }
            case .failure(let error):
                self.report(error)
                if self.isPanelVisible { self.reload() }
                else { self.needsReload = true }
            }
        }
    }

    func togglePin(_ record: ClipboardRecord) {
        perform({ try $0.setPinned(!record.isPinned, id: record.id) }) { [weak self] result in
            if case .failure(let error) = result { self?.report(error) }
            self?.pruneHistory()
        }
    }

    func delete(_ record: ClipboardRecord) {
        pendingDeletion = nil
        thumbnails.removeObject(forKey: record.id as NSUUID)
        unrenderableThumbnails.remove(record.id)
        inFlightThumbnails.removeValue(forKey: record.id)?.cancel()
        perform({ try $0.remove(id: record.id) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.report(L10n.text("已删除历史记录。", "History entry deleted."))
                if self.previewRecord?.id == record.id { self.goBack() }
                self.reload()
            case .failure(let error): self.report(error)
            }
        }
    }

    func showPreview(_ record: ClipboardRecord) {
        previewRecord = record
        previewPayload = nil
        selectedID = record.id
        page = .preview
        perform({ try $0.payload(for: record.id) }) { [weak self] result in
            guard let self, self.page == .preview, self.previewRecord?.id == record.id else { return }
            switch result {
            case .success(let payload): self.previewPayload = payload
            case .failure(let error): self.report(error)
            }
        }
    }

    func cachedThumbnail(for record: ClipboardRecord) -> NSImage? {
        thumbnails.object(forKey: record.id as NSUUID)
    }

    func loadThumbnail(for record: ClipboardRecord) async -> NSImage? {
        if let cached = cachedThumbnail(for: record) { return cached }
        guard record.kind == .image, !unrenderableThumbnails.contains(record.id), let store else { return nil }
        let recordID = record.id
        let task: Task<CGImage?, Never>
        if let existing = inFlightThumbnails[recordID] {
            task = existing
        } else {
            let pixelBox = CGSize(width: PanelStyle.thumbnailSize.width * PanelStyle.thumbnailScale,
                                  height: PanelStyle.thumbnailSize.height * PanelStyle.thumbnailScale)
            let renderer = thumbnailRenderer
            let created = Task<CGImage?, Never> {
                try? await renderer.render(recordID, from: store, fitting: pixelBox)
            }
            inFlightThumbnails[recordID] = created
            task = created
        }
        let rendered = await task.value
        inFlightThumbnails.removeValue(forKey: recordID)
        if let cached = cachedThumbnail(for: record) { return cached }
        guard let rendered else {
            if !Task.isCancelled { unrenderableThumbnails.insert(recordID) }
            return nil
        }
        let image = NSImage(cgImage: rendered, size: NSSize(width: CGFloat(rendered.width) / PanelStyle.thumbnailScale,
                                                            height: CGFloat(rendered.height) / PanelStyle.thumbnailScale))
        thumbnails.setObject(image, forKey: recordID as NSUUID, cost: rendered.bytesPerRow * rendered.height)
        return image
    }

    func goBack() {
        if isRecordingShortcut { cancelShortcutRecording() }
        page = .history
        previewRecord = nil
        previewPayload = nil
    }

    func paste(_ record: ClipboardRecord, plainTextOnly: Bool = false, copyOnly: Bool = false) {
        guard !isPasting else { return }
        isPasting = true
        let target = targetApplication
        perform({ try $0.payload(for: record.id) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.isPasting = false
                self.report(error)
            case .success(let payload):
                if copyOnly {
                    defer { self.isPasting = false }
                    do {
                        try self.pasteService.write(payload, plainTextOnly: plainTextOnly)
                        self.monitor.ignoreCurrentChange()
                        self.report(L10n.text("已复制。", "Copied."))
                    } catch { self.report(error) }
                    return
                }
                Task { @MainActor in
                    if self.pasteService.hasAccessibilityPermission, target != nil { self.hidePanel?() }
                    let outcome = await self.pasteService.paste(payload, to: target, plainTextOnly: plainTextOnly) {
                        self.monitor.ignoreCurrentChange()
                    }
                    self.isPasting = false
                    switch outcome {
                    case .pasted:
                        self.hasAccessibilityPermission = true
                        self.needsAccessibility = false
                        self.status = nil
                        self.goBack()
                        SoundService.paste(isEnabled: self.preferences.pasteSound)
                    case .needsAccessibility:
                        self.hasAccessibilityPermission = false
                        self.needsAccessibility = true
                        if self.promptedForAccessibility {
                            self.report(L10n.text("已复制。开启辅助功能权限后，可以自动粘贴。", "Copied. Enable Accessibility permission for automatic pasting."))
                        } else {
                            self.promptForAccessibility()
                            self.report(L10n.text("已复制。授权辅助功能后即可自动粘贴；若设置中已开启仍无效，请移除后重新添加。",
                                                  "Copied. Grant Accessibility to paste automatically. If it is already on in Settings, remove and re-add ElegantClipbar."))
                        }
                        self.restorePanel?()
                    case .copiedOnly(let reason):
                        self.needsAccessibility = false
                        self.report(reason)
                        self.restorePanel?()
                    case .failure(let reason):
                        self.report(reason, isError: true)
                        self.restorePanel?()
                    }
                }
            }
        }
    }

    func requestAccessibility() {
        promptForAccessibility()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func promptForAccessibility() {
        promptedForAccessibility = true
        pasteService.requestAccessibilityPermission()
        accessibilityGrantWatch?.cancel()
        accessibilityGrantWatch = Task { [weak self] in
            for _ in 0..<Self.accessibilityGrantCheckLimit {
                do { try await Task.sleep(for: Self.accessibilityGrantCheckInterval, tolerance: .milliseconds(250)) } catch { return }
                guard let self else { return }
                guard self.pasteService.hasAccessibilityPermission else { continue }
                self.hasAccessibilityPermission = true
                self.needsAccessibility = false
                self.report(L10n.text("辅助功能已开启，点击记录即可自动粘贴。", "Accessibility enabled. Click an item to paste it."))
                return
            }
        }
    }

    func startShortcutRecording() {
        suspendShortcut?()
        isRecordingShortcut = true
    }

    func cancelShortcutRecording() {
        isRecordingShortcut = false
        do { try registerShortcut?(preferences.shortcut) }
        catch { report(error) }
    }

    func updateShortcut(_ value: GlobalHotKey.Shortcut) {
        do {
            try registerShortcut?(value)
            preferences.shortcut = value
            isRecordingShortcut = false
            report(L10n.text("唤醒快捷键已更新。", "Shortcut updated."))
        } catch {
            isRecordingShortcut = false
            try? registerShortcut?(preferences.shortcut)
            report(error)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isDemo else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginEnabled = SMAppService.mainApp.status == .enabled
            if enabled && !loginEnabled {
                report(L10n.text("请在系统设置的登录项中允许 ElegantClipbar。", "Allow ElegantClipbar in System Settings → Login Items."))
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { report(error) }
    }

    func chooseExcludedApplication() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.application]
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = false
        setModalPresented?(true)
        picker.begin { [weak self] response in
            Task { @MainActor in
                guard let self else { return }
                self.setModalPresented?(false)
                guard response == .OK else { return }
                for url in picker.urls {
                    guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
                    if !self.preferences.excludedApps.contains(where: { $0.id == id }) {
                        self.preferences.excludedApps.append(ExcludedApp(id: id, name: url.deletingPathExtension().lastPathComponent))
                    }
                }
            }
        }
    }

    func exportBackup() {
        guard !backupBusy else { return }
        let picker = NSSavePanel()
        picker.nameFieldStringValue = "ElegantClipbar.clipbar"
        picker.allowedContentTypes = [UTType(filenameExtension: "clipbar") ?? .data]
        setModalPresented?(true)
        picker.begin { [weak self] response in
            Task { @MainActor in
                guard let self else { return }
                self.setModalPresented?(false)
                guard response == .OK, let url = picker.url else { return }
                self.backupBusy = true
                self.perform({ try $0.exportBackup(to: url) }) { [weak self] result in
                    self?.backupBusy = false
                    switch result {
                    case .success: self?.report(L10n.text("备份已导出。", "Backup exported."))
                    case .failure(let error): self?.report(error)
                    }
                }
            }
        }
    }

    func importBackup() {
        guard !backupBusy else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [UTType(filenameExtension: "clipbar") ?? .data]
        picker.allowsMultipleSelection = false
        setModalPresented?(true)
        picker.begin { [weak self] response in
            Task { @MainActor in
                guard let self else { return }
                self.setModalPresented?(false)
                guard response == .OK, let url = picker.url else { return }
                self.backupBusy = true
                self.perform({ try $0.importBackup(from: url) }) { [weak self] result in
                    guard let self else { return }
                    self.backupBusy = false
                    switch result {
                    case .success(let count):
                        self.report(L10n.text("已合并 \(count) 条新记录。", "Merged \(count) new entries."))
                        self.pruneHistory()
                    case .failure(let error): self.report(error)
                    }
                }
            }
        }
    }

    func retryStorage() {
        if store == nil {
            do { store = try ClipboardStore(directory: directory) }
            catch { report(error); return }
        }
        status = nil
        reload()
    }

    private func perform<Value>(_ operation: @escaping (ClipboardStore) throws -> Value,
                                completion: @escaping (Result<Value, Error>) -> Void) {
        guard let store else {
            isLoading = false
            completion(.failure(ClipboardStoreError.unavailable))
            return
        }
        io.async {
            let result = Result { try operation(store) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func performIfCurrent<Value>(token: UUID,
                                         _ operation: @escaping (ClipboardStore) throws -> Value,
                                         completion: @escaping (Result<Value, Error>) -> Void) {
        guard let store else {
            isLoading = false
            completion(.failure(ClipboardStoreError.unavailable))
            return
        }
        let gate = requestGate
        io.async {
            guard gate.isCurrent(token) else { return }
            let result = Result { try operation(store) }
            guard gate.isCurrent(token) else { return }
            DispatchQueue.main.async { completion(result) }
        }
    }
}

private final class RequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var current = UUID()

    func next() -> UUID {
        let token = UUID()
        lock.lock()
        current = token
        lock.unlock()
        return token
    }

    func isCurrent(_ token: UUID) -> Bool {
        lock.lock()
        let matches = current == token
        lock.unlock()
        return matches
    }
}

private actor ThumbnailRenderer {
    func render(_ id: UUID, from store: ClipboardStore, fitting pixelBox: CGSize) throws -> CGImage? {
        try Task.checkCancellation()
        return try store.payload(for: id).imageThumbnail(fitting: pixelBox)
    }
}
