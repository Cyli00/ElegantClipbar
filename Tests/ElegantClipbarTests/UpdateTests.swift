import Foundation
import Testing
@testable import ElegantClipbar

@Suite("Updates", .serialized)
struct UpdateTests {
    private let identifier = "app.elegantclipbar.ElegantClipbar"

    @Test func testVersionParsingAndOrdering() throws {
        #expect(AppVersion("v0.1.2")?.description == "0.1.2")
        #expect(AppVersion("0.1.2") == AppVersion("v0.1.2"))
        for invalid in ["0.1", "0.1.2-beta", "1.2.x", "+1.2.3", "1..2", "v", ""] {
            #expect(AppVersion(invalid) == nil, "\(invalid)")
        }
        #expect(try #require(AppVersion("0.1.10")) > #require(AppVersion("0.1.9")))
        #expect(try #require(AppVersion("1.0.0")) > #require(AppVersion("0.9.9")))
    }

    @Test func testLatestReleaseFeedIsValidatedAtEntry() throws {
        let release = try UpdateRelease.parse(latestReleaseJSON: feed())
        #expect(release.version.description == "0.2.0")
        #expect(release.archiveName == "ElegantClipbar-0.2.0-macOS-universal-portable.zip")
        #expect(release.archiveURL.absoluteString.hasSuffix("/v0.2.0/ElegantClipbar-0.2.0-macOS-universal-portable.zip"))
        #expect(release.archiveByteCount == 3_500_000)

        #expect(throws: UpdateError.invalidFeed) { try UpdateRelease.parse(latestReleaseJSON: feed(tag: "latest")) }
        #expect(throws: UpdateError.invalidFeed) { try UpdateRelease.parse(latestReleaseJSON: feed(prerelease: true)) }
        #expect(throws: UpdateError.invalidFeed) { try UpdateRelease.parse(latestReleaseJSON: Data("{}".utf8)) }
        #expect(throws: UpdateError.missingArchive) { try UpdateRelease.parse(latestReleaseJSON: feed(includeChecksum: false)) }
        #expect(throws: UpdateError.missingArchive) { try UpdateRelease.parse(latestReleaseJSON: feed(host: "http://github.com")) }
        #expect(throws: UpdateError.missingArchive) { try UpdateRelease.parse(latestReleaseJSON: feed(host: "https://example.com")) }
    }

    @Test func testCheckIsDueAfterIntervalOrClockRollback() {
        let now = Date()
        #expect(UpdateSchedule.isDue(lastCheck: nil, now: now, intervalDays: 7))
        #expect(!UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-6 * 86_400), now: now, intervalDays: 7))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-7 * 86_400), now: now, intervalDays: 7))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-86_400), now: now, intervalDays: 1))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(3_600), now: now, intervalDays: 30))
    }

    @Test func testInstallReplacesAppWithVerifiedPackage() async throws {
        try await withWorkspace { directory in
            let installed = try makeApp(in: directory.appendingPathComponent("installed"), version: "0.1.0")
            let release = try makeRelease(in: directory, version: "0.2.0")
            try await UpdateService().install(release, replacing: installed, bundleIdentifier: identifier)
            #expect(version(of: installed) == "0.2.0")
            #expect(try codesignVerifies(installed))
        }
    }

    @Test func testRejectedPackagesLeaveInstalledAppUntouched() async throws {
        try await withWorkspace { directory in
            let installed = try makeApp(in: directory.appendingPathComponent("installed"), version: "0.1.0")
            let corrupted = try makeRelease(in: directory.appendingPathComponent("corrupted"), version: "0.2.0", checksum: String(repeating: "0", count: 64))
            await #expect(throws: UpdateError.checksumMismatch) {
                try await UpdateService().install(corrupted, replacing: installed, bundleIdentifier: identifier)
            }
            let foreign = try makeRelease(in: directory.appendingPathComponent("foreign"), version: "0.2.0", identifier: "com.example.other")
            await #expect(throws: UpdateError.invalidArchive) {
                try await UpdateService().install(foreign, replacing: installed, bundleIdentifier: identifier)
            }
            let mislabeled = try makeRelease(in: directory.appendingPathComponent("mislabeled"), version: "0.2.0", bundledVersion: "0.1.9")
            await #expect(throws: UpdateError.invalidArchive) {
                try await UpdateService().install(mislabeled, replacing: installed, bundleIdentifier: identifier)
            }
            #expect(version(of: installed) == "0.1.0")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ECB_NETWORK_TESTS"] == "1"))
    func testPublishedReleaseInstallsOverOlderCopy() async throws {
        try await withWorkspace { directory in
            let installed = try makeApp(in: directory.appendingPathComponent("installed"), version: "0.0.1")
            let release = try await UpdateService().latestRelease()
            try await UpdateService().install(release, replacing: installed, bundleIdentifier: identifier)
            #expect(version(of: installed) == release.version.description)
            #expect(try codesignVerifies(installed))
        }
    }

    @MainActor
    @Test func testOnlyStorageErrorsOfferStorageRetry() throws {
        let suite = "app.elegantclipbar.tests.\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ElegantClipbarTests-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        let state = AppState(directory: directory, isDemo: true, preferences: Preferences(defaults: try #require(UserDefaults(suiteName: suite))))
        defer { state.stop() }
        state.report(ClipboardStoreError.unavailable)
        #expect(state.statusIsError && state.statusAction == .retryStorage)
        state.report(GlobalHotKey.RegistrationError(status: -9878))
        #expect(state.statusIsError && state.statusAction == nil)
    }

    private func feed(tag: String = "v0.2.0", prerelease: Bool = false, includeChecksum: Bool = true,
                      host: String = "https://github.com") -> Data {
        let base = "\(host)/Cyli00/ElegantClipbar/releases/download/\(tag)"
        let archive = "ElegantClipbar-0.2.0-macOS-universal-portable.zip"
        var assets: [[String: Any]] = [
            ["name": "ElegantClipbar-0.2.0-macOS-universal.dmg", "browser_download_url": "\(base)/x.dmg", "size": 4_000_000],
            ["name": archive, "browser_download_url": "\(base)/\(archive)", "size": 3_500_000]
        ]
        if includeChecksum {
            assets.append(["name": archive + ".sha256", "browser_download_url": "\(base)/\(archive).sha256", "size": 116])
        }
        let release: [String: Any] = [
            "tag_name": tag, "html_url": "https://github.com/Cyli00/ElegantClipbar/releases/tag/\(tag)",
            "draft": false, "prerelease": prerelease, "assets": assets
        ]
        return try! JSONSerialization.data(withJSONObject: release)
    }

    private func withWorkspace(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ElegantClipbarUpdateTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    private func makeApp(in directory: URL, version: String, identifier: String? = nil) throws -> URL {
        let app = directory.appendingPathComponent("ElegantClipbar.app", isDirectory: true)
        let executables = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: executables, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": identifier ?? self.identifier, "CFBundleShortVersionString": version,
            "CFBundleExecutable": "ElegantClipbar", "CFBundleName": "ElegantClipbar", "CFBundlePackageType": "APPL"
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: executables.appendingPathComponent("ElegantClipbar").path)
        try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        return app
    }

    private func makeRelease(in directory: URL, version: String, identifier: String? = nil,
                             bundledVersion: String? = nil, checksum: String? = nil) throws -> UpdateRelease {
        let app = try makeApp(in: directory.appendingPathComponent("build"), version: bundledVersion ?? version, identifier: identifier)
        let name = "ElegantClipbar-\(version)-macOS-universal-portable.zip"
        let archive = directory.appendingPathComponent(name)
        try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", app.path, archive.path])
        let digest = try checksum ?? output("/usr/bin/shasum", ["-a", "256", archive.path]).prefix(64).description
        let checksumFile = directory.appendingPathComponent(name + ".sha256")
        try Data("\(digest)  \(name)\n".utf8).write(to: checksumFile)
        let size = try #require(try FileManager.default.attributesOfItem(atPath: archive.path)[.size] as? Int)
        return UpdateRelease(version: try #require(AppVersion(version)), pageURL: directory, archiveName: name,
                             archiveURL: archive, archiveByteCount: size, checksumURL: checksumFile)
    }

    private func version(of app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    private func codesignVerifies(_ app: URL) throws -> Bool {
        (try? run("/usr/bin/codesign", ["--verify", "--strict", app.path])) != nil
    }

    @discardableResult
    private func output(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.invalidArchive }
        return String(decoding: data, as: UTF8.self)
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        try output(tool, arguments)
    }
}
