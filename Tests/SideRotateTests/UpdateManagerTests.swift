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

    @Test("parseRelease decodes GitHub API JSON and selects PivotDesk ZIP asset")
    func testParseGitHubReleaseJSONSelectsZipAsset() throws {
        let json = """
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
            }
          ]
        }
        """

        let data = try #require(json.data(using: .utf8))
        let release = try UpdateManager.parseRelease(from: data)

        #expect(release.version == AppVersion(major: 1, minor: 1, patch: 0))
        #expect(release.assetName == "PivotDesk-v1.1.0.zip")
        #expect(release.downloadAssetURL?.lastPathComponent == "PivotDesk-v1.1.0.zip")
    }

    @Test("currentAppVersion returns a non-empty valid semver")
    func testCurrentAppVersionReturnsNonEmptySemver() {
        let versionString = UpdateManager.currentAppVersion()
        #expect(!versionString.isEmpty)
        #expect(AppVersion(string: versionString) != nil)
    }
}
