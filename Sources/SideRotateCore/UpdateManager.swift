import AppKit
import CryptoKit
import Darwin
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
    public let sha256AssetURL: URL?

    public init(
        tagName: String,
        version: AppVersion,
        releaseNotes: String,
        htmlURL: URL,
        downloadAssetURL: URL?,
        assetName: String?,
        sha256AssetURL: URL? = nil
    ) {
        self.tagName = tagName
        self.version = version
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.downloadAssetURL = downloadAssetURL
        self.assetName = assetName
        self.sha256AssetURL = sha256AssetURL
    }
}

/// Current state of the self-update lifecycle.
public enum UpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(ReleaseInfo)
    case downloading
    case readyToInstall(ReleaseInfo, extractedAppURL: URL)
    case installing
    case failed(String)
}

/// Errors thrown during update checking, downloading, or installation.
public enum UpdateError: Error, LocalizedError, Equatable {
    case invalidResponse
    case missingAsset
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)
    case appBundleNotFoundInArchive

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Resposta inválida da API do GitHub Releases."
        case .missingAsset:
            return "Nenhum pacote ZIP encontrado para esta versão."
        case .checksumMismatch(let expected, let actual):
            return "Falha na verificação de integridade SHA-256 da atualização. O arquivo baixado pode estar corrompido (esperado: \(expected.prefix(12))…, obtido: \(actual.prefix(12))…)."
        case .extractionFailed(let details):
            return "Falha ao extrair o pacote de atualização: \(details)"
        case .appBundleNotFoundInArchive:
            return "O pacote PivotDesk.app não foi encontrado no arquivo baixado."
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

        let allAssets = (payload.assets ?? []).compactMap { asset -> (name: String, url: URL)? in
            guard let url = URL(string: asset.browserDownloadURL) else {
                return nil
            }
            return (asset.name, url)
        }

        let zipAssets = allAssets.filter { $0.name.lowercased().hasSuffix(".zip") }
        let chosenAsset = zipAssets.first(where: { $0.name.localizedCaseInsensitiveContains("PivotDesk") })
            ?? zipAssets.first

        let shaAssets = allAssets.filter { $0.name.lowercased().hasSuffix(".sha256") }
        let chosenSHA: URL?
        if let zipName = chosenAsset?.name {
            chosenSHA = shaAssets.first(where: { $0.name.caseInsensitiveCompare("\(zipName).sha256") == .orderedSame })?.url
                ?? shaAssets.first(where: { $0.name.lowercased().hasSuffix(".zip.sha256") && $0.name.localizedCaseInsensitiveContains("PivotDesk") })?.url
                ?? shaAssets.first?.url
        } else {
            chosenSHA = shaAssets.first(where: { $0.name.lowercased().hasSuffix(".zip.sha256") && $0.name.localizedCaseInsensitiveContains("PivotDesk") })?.url
                ?? shaAssets.first?.url
        }

        return ReleaseInfo(
            tagName: payload.tagName,
            version: version,
            releaseNotes: payload.body ?? "",
            htmlURL: htmlURL,
            downloadAssetURL: chosenAsset?.url,
            assetName: chosenAsset?.name,
            sha256AssetURL: chosenSHA
        )
    }

    /// Extracts the first 64-character hexadecimal SHA-256 token from `shasum` output or raw checksum text.
    public static func parseSHA256Checksum(_ text: String) -> String? {
        let tokens = text.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count == 64 else { continue }
            let isHex = trimmed.unicodeScalars.allSatisfy { scalar in
                (scalar.value >= 48 && scalar.value <= 57) || // 0-9
                (scalar.value >= 65 && scalar.value <= 70) || // A-F
                (scalar.value >= 97 && scalar.value <= 102)   // a-f
            }
            if isHex {
                return trimmed.lowercased()
            }
        }
        return nil
    }

    /// Computes the lowercase hex SHA-256 digest of a file in streaming 64 KB chunks.
    public static func computeSHA256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 65_536
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty {
                break
            }
            hasher.update(data: chunk)
        }

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Verifies that `fileURL` matches the provided SHA-256 hex string (or `shasum` line).
    public static func verifySHA256(of fileURL: URL, expectedHex: String) throws -> Bool {
        guard let normalizedExpected = parseSHA256Checksum(expectedHex) else {
            return false
        }
        let actual = try computeSHA256(of: fileURL)
        return actual == normalizedExpected
    }

    /// Queries the latest GitHub Release and compares it against the current version.
    public func checkForUpdates(currentVersion: String? = nil) async -> UpdateStatus {
        let currentVerString = currentVersion ?? Self.currentAppVersion()
        guard let currentVer = AppVersion(string: currentVerString) else {
            return .failed("Versão atual inválida: \(currentVerString)")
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

    private static let tempZipURL = URL(fileURLWithPath: "/tmp/PivotDesk-update-archive.zip")
    private static let extractDirURL = URL(fileURLWithPath: "/tmp/PivotDesk-update-extracted", isDirectory: true)
    private static let scriptURL = URL(fileURLWithPath: "/tmp/pivotdesk-apply-update.sh")

    /// Removes any temporary update archive and extracted files from `/tmp`.
    public func cleanupTemporaryFiles() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: Self.tempZipURL)
        try? fileManager.removeItem(at: Self.extractDirURL)
    }

    /// Downloads the release ZIP, validates SHA-256 on a background thread, extracts via `ditto`, and returns the extracted `.app` URL.
    public func prepareUpdate(release: ReleaseInfo) async throws -> URL {
        guard let assetURL = release.downloadAssetURL else {
            throw UpdateError.missingAsset
        }

        let fileManager = FileManager.default
        cleanupTemporaryFiles()

        let (downloadedURL, response) = try await URLSession.shared.download(from: assetURL)
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw UpdateError.invalidResponse
        }

        try fileManager.moveItem(at: downloadedURL, to: Self.tempZipURL)

        // Verify SHA-256 off the MainActor before extracting.
        if let shaURL = release.sha256AssetURL {
            let (shaData, shaResponse) = try await URLSession.shared.data(from: shaURL)
            if let httpSha = shaResponse as? HTTPURLResponse,
               !(200...299).contains(httpSha.statusCode) {
                cleanupTemporaryFiles()
                throw UpdateError.invalidResponse
            }
            let shaText = String(data: shaData, encoding: .utf8) ?? ""
            let expectedHex = Self.parseSHA256Checksum(shaText)
            let tempZipURL = Self.tempZipURL
            let actualHex = try await Task.detached(priority: .userInitiated) {
                try Self.computeSHA256(of: tempZipURL)
            }.value

            guard let expectedHex, actualHex == expectedHex else {
                cleanupTemporaryFiles()
                throw UpdateError.checksumMismatch(expected: expectedHex ?? "inválido", actual: actualHex)
            }
        }

        try fileManager.createDirectory(at: Self.extractDirURL, withIntermediateDirectories: true)

        let tempZipPath = Self.tempZipURL.path
        let extractDirPath = Self.extractDirURL.path
        let dittoError: String? = try await Task.detached(priority: .userInitiated) {
            let dittoProcess = Process()
            dittoProcess.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            dittoProcess.arguments = ["-xk", tempZipPath, extractDirPath]

            let errorPipe = Pipe()
            dittoProcess.standardError = errorPipe
            try dittoProcess.run()
            dittoProcess.waitUntilExit()

            if dittoProcess.terminationStatus != 0 {
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                return String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(dittoProcess.terminationStatus)"
            }
            return nil
        }.value

        if let dittoError {
            cleanupTemporaryFiles()
            throw UpdateError.extractionFailed(dittoError)
        }

        guard let extractedAppURL = Self.findAppBundle(in: Self.extractDirURL) else {
            cleanupTemporaryFiles()
            throw UpdateError.appBundleNotFoundInArchive
        }

        return extractedAppURL
    }

    /// Schedules replacement of the installed `.app` bundle, removes quarantine, cleans up `/tmp`, and terminates the app to relaunch.
    public func applyPreparedUpdate(
        extractedAppURL: URL,
        beforeTerminate: @MainActor () -> Void
    ) async throws {
        let targetURL: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            targetURL = Bundle.main.bundleURL
        } else {
            targetURL = URL(fileURLWithPath: "/Applications/PivotDesk.app")
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptContent = """
        #!/bin/sh
        attempts=0
        while kill -0 \(pid) 2>/dev/null; do
            attempts=$((attempts + 1))
            if [ "$attempts" -eq 10 ]; then
                kill -TERM \(pid) 2>/dev/null || true
            elif [ "$attempts" -ge 25 ]; then
                kill -KILL \(pid) 2>/dev/null || true
                break
            fi
            sleep 0.2
        done
        rm -rf "\(targetURL.path)" && /usr/bin/ditto "\(extractedAppURL.path)" "\(targetURL.path)"
        /usr/bin/xattr -cr "\(targetURL.path)" 2>/dev/null || true
        rm -rf "\(Self.tempZipURL.path)" "\(Self.extractDirURL.path)" /tmp/PivotDesk-update-*
        sleep 0.3
        /usr/bin/open "\(targetURL.path)"
        """

        try scriptContent.write(to: Self.scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Self.scriptURL.path)

        await MainActor.run {
            beforeTerminate()
        }

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = [
            "-c",
            "/usr/bin/nohup /bin/sh \"\(Self.scriptURL.path)\" >/tmp/pivotdesk-update.log 2>&1 </dev/null &"
        ]
        try launcher.run()

        // Allow WindowServer a brief moment to finish tearing down the virtual display before exiting.
        try? await Task.sleep(nanoseconds: 150_000_000)

        await MainActor.run {
            NSApp.terminate(nil)
            Darwin.exit(0)
        }
    }

    /// Downloads the release ZIP, validates SHA-256 when provided, extracts it, asks for relaunch confirmation, and schedules replacement.
    public func downloadAndInstall(
        release: ReleaseInfo,
        confirmRelaunch: @MainActor () -> Bool = { true },
        beforeTerminate: @MainActor () -> Void
    ) async throws {
        let extractedAppURL = try await prepareUpdate(release: release)
        let shouldRelaunch = await MainActor.run {
            confirmRelaunch()
        }
        guard shouldRelaunch else {
            cleanupTemporaryFiles()
            return
        }
        try await applyPreparedUpdate(extractedAppURL: extractedAppURL, beforeTerminate: beforeTerminate)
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
