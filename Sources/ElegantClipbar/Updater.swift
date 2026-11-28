import CryptoKit
import Foundation

struct AppVersion: Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    static let current = AppVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")

    init?(_ text: String) {
        let digits = text.hasPrefix("v") ? text.dropFirst() : Substring(text)
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ (1...9).contains($0.count) && $0.allSatisfy { ("0"..."9").contains($0) } }) else { return nil }
        let values = parts.compactMap { Int($0) }
        major = values[0]
        minor = values[1]
        patch = values[2]
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

struct UpdateRelease: Equatable {
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/Cyli00/ElegantClipbar/releases/latest")!
    static let maximumArchiveBytes = 200 * 1_024 * 1_024

    let version: AppVersion
    let pageURL: URL
    let archiveName: String
    let archiveURL: URL
    let archiveByteCount: Int
    let checksumURL: URL

    static func parse(latestReleaseJSON data: Data) throws -> UpdateRelease {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
            let size: Int
        }
        struct Release: Decodable {
            let tagName: String
            let htmlUrl: URL
            let draft: Bool?
            let prerelease: Bool?
            let assets: [Asset]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let release = try? decoder.decode(Release.self, from: data),
              release.draft != true, release.prerelease != true,
              let version = AppVersion(release.tagName), isGitHub(release.htmlUrl) else {
            throw UpdateError.invalidFeed
        }
        let archiveName = "ElegantClipbar-\(version)-macOS-universal-portable.zip"
        guard let archive = release.assets.first(where: { $0.name == archiveName }),
              let checksum = release.assets.first(where: { $0.name == archiveName + ".sha256" }),
              isGitHub(archive.browserDownloadUrl), isGitHub(checksum.browserDownloadUrl),
              (1...maximumArchiveBytes).contains(archive.size) else {
            throw UpdateError.missingArchive
        }
        return UpdateRelease(version: version, pageURL: release.htmlUrl, archiveName: archiveName,
                             archiveURL: archive.browserDownloadUrl, archiveByteCount: archive.size,
                             checksumURL: checksum.browserDownloadUrl)
    }

    private static func isGitHub(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com"
    }
}

enum UpdateSchedule {
    static let intervalChoices = [1, 7, 30]
    static let defaultIntervalDays = 7

    static func isDue(lastCheck: Date?, now: Date, intervalDays: Int) -> Bool {
        guard let lastCheck, lastCheck <= now else { return true }
        return now.timeIntervalSince(lastCheck) >= Double(intervalDays) * 86_400
    }
}

struct UpdateService {
    private let session: URLSession

    init(session: URLSession = UpdateService.makeSession()) {
        self.session = session
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        return URLSession(configuration: configuration)
    }

    static func installableBundleURL(_ bundleURL: URL) -> URL? {
        let fileManager = FileManager.default
        guard bundleURL.pathExtension == "app", !bundleURL.path.contains("/AppTranslocation/"),
              fileManager.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path),
              fileManager.isWritableFile(atPath: bundleURL.path) else { return nil }
        return bundleURL
    }

    static func relaunch(_ appURL: URL, afterExitOf processIdentifier: Int32) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "for _ in $(seq 1 100); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.1; done; /usr/bin/open \"$2\"",
                             "sh", String(processIdentifier), appURL.path]
        try process.run()
    }

    func latestRelease() async throws -> UpdateRelease {
        var request = URLRequest(url: UpdateRelease.latestReleaseAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, response) = try await session.data(for: request)
        try Self.requireSuccess(response)
        guard data.count <= 1_048_576 else { throw UpdateError.invalidFeed }
        return try UpdateRelease.parse(latestReleaseJSON: data)
    }

    func install(_ release: UpdateRelease, replacing appURL: URL, bundleIdentifier: String) async throws {
        let fileManager = FileManager.default
        let workspace = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: appURL, create: true)
        defer { try? fileManager.removeItem(at: workspace) }
        let expectedDigest = try await expectedSHA256(of: release)
        let (downloaded, response) = try await session.download(from: release.archiveURL)
        try Self.requireSuccess(response)
        let archive = workspace.appendingPathComponent(release.archiveName)
        try fileManager.moveItem(at: downloaded, to: archive)
        guard (try fileManager.attributesOfItem(atPath: archive.path)[.size] as? Int) == release.archiveByteCount else {
            throw UpdateError.invalidArchive
        }
        guard try Self.sha256(of: archive) == expectedDigest else { throw UpdateError.checksumMismatch }
        let extracted = workspace.appendingPathComponent("extracted", isDirectory: true)
        try await Self.run("/usr/bin/ditto", ["-x", "-k", archive.path, extracted.path])
        let newApp = extracted.appendingPathComponent("ElegantClipbar.app", isDirectory: true)
        try await Self.validate(newApp, bundleIdentifier: bundleIdentifier, version: release.version)
        _ = try fileManager.replaceItemAt(appURL, withItemAt: newApp)
    }

    private func expectedSHA256(of release: UpdateRelease) async throws -> String {
        let (data, response) = try await session.data(from: release.checksumURL)
        try Self.requireSuccess(response)
        let fields = data.count <= 1_024 ? (String(data: data, encoding: .utf8) ?? "").split(whereSeparator: \.isWhitespace) : []
        guard fields.count == 2, fields[1] == release.archiveName,
              fields[0].count == 64, fields[0].allSatisfy(\.isHexDigit) else { throw UpdateError.invalidArchive }
        return fields[0].lowercased()
    }

    private static func requireSuccess(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateError.http(http.statusCode)
        }
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func validate(_ app: URL, bundleIdentifier: String, version: AppVersion) async throws {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleIdentifier,
              (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == version,
              let executable = info["CFBundleExecutable"] as? String, !executable.contains("/"),
              FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/\(executable)").path) else {
            throw UpdateError.invalidArchive
        }
        try await run("/usr/bin/codesign", ["--verify", "--strict", app.path])
    }

    private static func run(_ executable: String, _ arguments: [String], timeout: Duration = .seconds(60)) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let deadline = Task {
            try await Task.sleep(for: timeout)
            if process.isRunning { process.terminate() }
        }
        defer { deadline.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { finished in
                    if finished.terminationReason == .exit && finished.terminationStatus == 0 {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: UpdateError.invalidArchive)
                    }
                }
                do { try process.run() } catch { continuation.resume(throwing: error) }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

enum UpdateError: LocalizedError, Equatable {
    case invalidFeed
    case missingArchive
    case http(Int)
    case invalidArchive
    case checksumMismatch

    var errorDescription: String? {
        switch self {
        case .invalidFeed: return L10n.text("无法读取版本信息。", "Could not read release information.")
        case .missingArchive: return L10n.text("新版本缺少安装包。", "The new release has no installable package.")
        case .http(let code): return L10n.text("更新服务器返回错误（\(code)）。", "The update server returned an error (\(code)).")
        case .invalidArchive: return L10n.text("安装包无效或已损坏。", "The update package is invalid or damaged.")
        case .checksumMismatch: return L10n.text("安装包校验失败。", "The update package failed verification.")
        }
    }
}
