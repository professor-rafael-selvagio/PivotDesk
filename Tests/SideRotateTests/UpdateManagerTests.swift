import Foundation
import Testing
@testable import SideRotateCore

@Suite("UpdateManager Tests")
struct UpdateManagerTests {

    @Test("AppVersion parses and compares semantic versions")
    func testAppVersionParsingAndComparison() throws {
        let v123 = try #require(AppVersion(string: "v1.2.3"))
        let v120 = try #require(AppVersion(string: "1.2.0"))
        #expect(v123 > v120)

        let v10 = try #require(AppVersion(string: "1.0"))
        #expect(v10 == AppVersion(major: 1, minor: 0, patch: 0))

        #expect(AppVersion(string: "abc") == nil)
    }

    @Test("parseRelease decodes GitHub API JSON and selects PivotDesk ZIP and SHA-256 assets")
    func testParseGitHubReleaseJSONSelectsZipAsset() throws {
        let jsonWithSHA = """
        {
          "tag_name": "v1.1.0",
          "body": "Bug fixes and performance improvements.",
          "html_url": "https://github.com/professor-rafael-selvagio/PivotDesk/releases/tag/v1.1.0",
          "assets": [
            {
              "name": "PivotDesk-v1.1.0.dmg",
              "browser_download_url": "https://github.com/professor-rafael-selvagio/PivotDesk/releases/download/v1.1.0/PivotDesk-v1.1.0.dmg"
            },
            {
              "name": "PivotDesk-v1.1.0.zip",
              "browser_download_url": "https://github.com/professor-rafael-selvagio/PivotDesk/releases/download/v1.1.0/PivotDesk-v1.1.0.zip"
            },
            {
              "name": "PivotDesk-v1.1.0.zip.sha256",
              "browser_download_url": "https://github.com/professor-rafael-selvagio/PivotDesk/releases/download/v1.1.0/PivotDesk-v1.1.0.zip.sha256"
            }
          ]
        }
        """

        let dataWithSHA = try #require(jsonWithSHA.data(using: .utf8))
        let releaseWithSHA = try UpdateManager.parseRelease(from: dataWithSHA)

        #expect(releaseWithSHA.version == AppVersion(major: 1, minor: 1, patch: 0))
        #expect(releaseWithSHA.assetName == "PivotDesk-v1.1.0.zip")
        #expect(releaseWithSHA.downloadAssetURL?.lastPathComponent == "PivotDesk-v1.1.0.zip")
        #expect(releaseWithSHA.sha256AssetURL?.lastPathComponent == "PivotDesk-v1.1.0.zip.sha256")

        let jsonWithoutSHA = """
        {
          "tag_name": "v1.1.0",
          "body": "No checksum attached.",
          "html_url": "https://github.com/professor-rafael-selvagio/PivotDesk/releases/tag/v1.1.0",
          "assets": [
            {
              "name": "PivotDesk-v1.1.0.zip",
              "browser_download_url": "https://github.com/professor-rafael-selvagio/PivotDesk/releases/download/v1.1.0/PivotDesk-v1.1.0.zip"
            }
          ]
        }
        """

        let dataWithoutSHA = try #require(jsonWithoutSHA.data(using: .utf8))
        let releaseWithoutSHA = try UpdateManager.parseRelease(from: dataWithoutSHA)
        #expect(releaseWithoutSHA.sha256AssetURL == nil)
    }

    @Test("parseSHA256Checksum extracts 64-char hex from shasum output and rejects invalid text")
    func testParseSHA256ChecksumValidAndInvalid() {
        let validUpper = "E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855"
        let shasumLine = "\(validUpper)  PivotDesk-v1.0.0.zip\n"

        #expect(UpdateManager.parseSHA256Checksum(shasumLine) == validUpper.lowercased())
        #expect(UpdateManager.parseSHA256Checksum("not-a-valid-checksum") == nil)
        #expect(UpdateManager.parseSHA256Checksum("zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz") == nil)
    }

    @Test("verifySHA256 validates matching temp file and rejects corrupted temp file")
    func testVerifySHA256WithTempFileValidAndCorrupted() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pivotdesk-sha256-test-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let payload = Data("PivotDesk SHA-256 verification payload".utf8)
        try payload.write(to: tempURL)

        let expectedHash = try UpdateManager.computeSHA256(of: tempURL)
        #expect(expectedHash.count == 64)
        #expect(try UpdateManager.verifySHA256(of: tempURL, expectedHex: "\(expectedHash)  PivotDesk.zip"))

        let corruptedHash = String(repeating: "0", count: 64)
        #expect(try UpdateManager.verifySHA256(of: tempURL, expectedHex: corruptedHash) == false)
    }

    @Test("currentAppVersion returns a non-empty valid semver")
    func testCurrentAppVersionReturnsNonEmptySemver() {
        let versionString = UpdateManager.currentAppVersion()
        #expect(!versionString.isEmpty)
        #expect(AppVersion(string: versionString) != nil)
    }
}
