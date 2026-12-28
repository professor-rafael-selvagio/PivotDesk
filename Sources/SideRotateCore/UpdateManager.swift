import AppKit
import Foundation

/// Semantic version representation for PivotDesk releases.
public struct AppVersion: Comparable, Equatable, Hashable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Parses a version string such as `"v1.2.3"`, `"1.2"`, or `"1.2.3-beta.1"`.
    public init?(string: String) {
        var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }

        let core = trimmed.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else {
            return nil
        }

        guard let major = Int(parts[0]), major >= 0,
              let minor = Int(parts[1]), minor >= 0 else {
            return nil
        }

        let patch: Int
        if parts.count == 3 {
            guard let parsedPatch = Int(parts[2]), parsedPatch >= 0 else {
                return nil
            }
            patch = parsedPatch
        } else {
            patch = 0
        }

        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var stringValue: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

/// Metadata for a published GitHub release.
public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: AppVersion
    public let releaseNotes: String
    public let htmlURL: URL
    public let downloadAssetURL: URL?
    public let assetName: String?

    public init(
        tagName: String,
        version: AppVersion,
        releaseNotes: String,
        htmlURL: URL,
        downloadAssetURL: URL?,
        assetName: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.downloadAssetURL = downloadAssetURL
        self.assetName = assetName
    }
}

/// Current state of the self-update lifecycle.
public enum UpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(ReleaseInfo)
    case downloading
    case installing
    case failed(String)
}

/// Errors thrown during update checking, downloading, or installation.
public enum UpdateError: Error, LocalizedError, Equatable {
    case invalidResponse
    case missingAsset
    case extractionFailed(String)
    case appBundleNotFoundInArchive

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid response from GitHub Releases API."
        case .missingAsset:
            return "No downloadable ZIP asset was found for this release."
        case .extractionFailed(let details):
            return "Failed to extract update archive: \(details)"
        case .appBundleNotFoundInArchive:
            return "Application bundle was not found in the downloaded archive."
        }
    }
}

/// Checks GitHub Releases for newer PivotDesk builds and installs ZIP updates in place.
public final class UpdateManager: @unchecked Sendable {
    public let owner: String
    public let repo: String

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        let tagName: String
        let body: String?
        let htmlURL: String
        let assets: [Asset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case body
            case htmlURL = "html_url"
            case assets
        }
    }

    public init(owner: String = "professor-rafael-selvagio", repo: String = "PivotDesk") {
        self.owner = owner
        self.repo = repo
    }

    /// Returns the running app's semantic version string from its bundle Info.plist, defaulting to `"1.0.0"`.
    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        if let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "1.0.0"
    }

    /// Parses a GitHub Releases API JSON payload into a `ReleaseInfo` value.
    public static func parseRelease(from data: Data) throws -> ReleaseInfo {
        let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        guard let version = AppVersion(string: payload.tagName),
              let htmlURL = URL(string: payload.htmlURL) else {
            throw UpdateError.invalidResponse
        }

        let zipAssets = (payload.assets ?? []).compactMap { asset -> (name: String, url: URL)? in
            guard asset.name.lowercased().hasSuffix(".zip"),
                  let url = URL(string: asset.browserDownloadURL) else {
                return nil
            }
            return (asset.name, url)
        }

        let chosenAsset = zipAssets.first(where: { $0.name.localizedCaseInsensitiveContains("PivotDesk") })
            ?? zipAssets.first

        return ReleaseInfo(
            tagName: payload.tagName,
            version: version,
            releaseNotes: payload.body ?? "",
            htmlURL: htmlURL,
            downloadAssetURL: chosenAsset?.url,
            assetName: chosenAsset?.name
        )
    }

    /// Queries the latest GitHub Release and compares it against the current version.
    public func checkForUpdates(currentVersion: String? = nil) async -> UpdateStatus {
        let currentVerString = currentVersion ?? Self.currentAppVersion()
        guard let currentVer = AppVersion(string: currentVerString) else {
            return .failed("Invalid current version: \(currentVerString)")
        }

        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") else {
            return .failed(UpdateError.invalidResponse.localizedDescription)
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PivotDesk", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return .failed(UpdateError.invalidResponse.localizedDescription)
            }

            if httpResponse.statusCode == 404 {
                return .upToDate(currentVersion: currentVerString)
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                return .failed(UpdateError.invalidResponse.localizedDescription)
            }

            let release = try Self.parseRelease(from: data)
            if release.version > currentVer {
                return .updateAvailable(release)
            }
            return .upToDate(currentVersion: currentVerString)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Downloads the release ZIP, extracts it, schedules an in-place replacement script, and terminates the app.
    public func downloadAndInstall(release: ReleaseInfo, beforeTerminate: @MainActor () -> Void) async throws {
        guard let assetURL = release.downloadAssetURL else {
            throw UpdateError.missingAsset
        }

        let fileManager = FileManager.default
        let tempZipURL = URL(fileURLWithPath: "/tmp/PivotDesk-update-archive.zip")
        let extractDirURL = URL(fileURLWithPath: "/tmp/PivotDesk-update-extracted", isDirectory: true)
        let scriptURL = URL(fileURLWithPath: "/tmp/pivotdesk-apply-update.sh")

        try? fileManager.removeItem(at: tempZipURL)
        try? fileManager.removeItem(at: extractDirURL)

        let (downloadedURL, response) = try await URLSession.shared.download(from: assetURL)
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw UpdateError.invalidResponse
        }

        try fileManager.moveItem(at: downloadedURL, to: tempZipURL)
        try fileManager.createDirectory(at: extractDirURL, withIntermediateDirectories: true)

        let dittoProcess = Process()
        dittoProcess.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoProcess.arguments = ["-xk", tempZipURL.path, extractDirURL.path]

        let errorPipe = Pipe()
        dittoProcess.standardError = errorPipe
        try dittoProcess.run()
        dittoProcess.waitUntilExit()

        if dittoProcess.terminationStatus != 0 {
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorText = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(dittoProcess.terminationStatus)"
            throw UpdateError.extractionFailed(errorText)
        }

        guard let extractedAppURL = Self.findAppBundle(in: extractDirURL) else {
            throw UpdateError.appBundleNotFoundInArchive
        }

        let targetURL: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            targetURL = Bundle.main.bundleURL
        } else {
            targetURL = URL(fileURLWithPath: "/Applications/PivotDesk.app")
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptContent = """
        #!/bin/sh
        while kill -0 \(pid) 2>/dev/null; do
            sleep 0.2
        done
        rm -rf "\(targetURL.path)" && /usr/bin/ditto "\(extractedAppURL.path)" "\(targetURL.path)"
        open "\(targetURL.path)"
        rm -rf /tmp/PivotDesk-update-*
        """

        try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)

        await MainActor.run {
            beforeTerminate()
        }

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = [scriptURL.path]
        try launcher.run()

        await MainActor.run {
            NSApp.terminate(nil)
        }
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var fallbackApp: URL?
        for case let url as URL in enumerator {
            if url.pathExtension.lowercased() == "app" {
                if url.lastPathComponent == "PivotDesk.app" {
                    return url
                }
                if fallbackApp == nil {
                    fallbackApp = url
                }
                enumerator.skipDescendants()
            }
        }
        return fallbackApp
    }
}
