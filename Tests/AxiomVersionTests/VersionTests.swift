import XCTest
@testable import AxiomVersion

final class VersionTests: XCTestCase {
    func testNumericBetaAndStablePrecedence() throws {
        let beta2 = try SemanticVersion("v0.1.0-beta.2"), beta10 = try SemanticVersion("0.1.0-beta.10"), stable = try SemanticVersion("0.1.0")
        XCTAssertLessThan(beta2, beta10); XCTAssertLessThan(beta10, stable)
        XCTAssertFalse(beta10.isUpdate(over: stable, channel: .beta))
        XCTAssertTrue(stable.isUpdate(over: beta10, channel: .beta))
        XCTAssertFalse(beta10.isUpdate(over: beta2, channel: .stable))
        XCTAssertLessThan(try SemanticVersion("1.9.0"), try SemanticVersion("1.10.0"))
    }
    func testBuildMetadataDoesNotChangePrecedence() throws {
        XCTAssertEqual(try SemanticVersion("1.0.0+abc"), try SemanticVersion("1.0.0+xyz"))
        XCTAssertFalse(try SemanticVersion("1.0.0+xyz").isUpdate(over: SemanticVersion("1.0.0+abc"), channel: .stable))
    }
    func testRejectMalformedVersions() {
        for value in ["1.0", "01.0.0", "1.0.0-beta.01", "1.0.0-", "1.0.0+", "1.0.0-beta..1", "1.0.0/evil"] { XCTAssertThrowsError(try SemanticVersion(value), value) }
    }
    func testReleaseChannelAndNoDowngradeSelection() throws {
        let url = URL(string: "https://github.com/airanluo-dot/Axiom/releases")!
        let releases = [ReleaseCandidate(tag: "v0.1.0-beta.9", prerelease: true, url: url), .init(tag: "v0.1.0-beta.10", prerelease: true, url: url), .init(tag: "v0.0.9", prerelease: false, url: url)]
        XCTAssertEqual(UpdateSelector.newest(releases, installed: try .init("0.1.0-beta.1"), channel: .beta)?.tag, "v0.1.0-beta.10")
        XCTAssertNil(UpdateSelector.newest(releases, installed: try .init("0.1.0"), channel: .beta))
        XCTAssertNil(UpdateSelector.newest(releases, installed: try .init("0.1.0-beta.1"), channel: .stable))
    }
    func testCanonicalVersionFields() throws {
        let version = ReleaseVersion.current
        XCTAssertEqual(try SemanticVersion(version.semver).description, version.semver)
        XCTAssertNotNil(Int(version.buildNumber)); XCTAssertFalse(version.marketingVersion.contains("beta"))
        #if os(Windows)
        XCTAssertEqual(version.tag, "windows-v" + version.semver)
        #else
        XCTAssertEqual(version.tag, "v" + version.semver)
        #endif
    }
    func testWindowsReleaseSelectionStaysInItsOwnChannelAndRepository() throws {
        func release(_ tag: String, beta: Bool = true) -> ReleaseCandidate {
            .init(tag: tag, prerelease: beta, url: URL(string: "https://github.com/airanluo-dot/Axiom/releases/tag/" + tag)!)
        }
        var items = [release("windows-v0.1.0-beta.10"), release("windows-v0.1.0-beta.2"),
                     release("v2.0.0", beta: false), release("windows-v3.0.0-beta.2", beta: false),
                     release("windows-v9.0.0-beta.4+preview"),
                     ReleaseCandidate(tag: "windows-v4.0.0", prerelease: false, url: URL(string: "https://example.com")!)]
        let installed = try SemanticVersion("0.1.0-beta.1")
        XCTAssertEqual(UpdateSelector.newestWindows(items, installed: installed, channel: .beta)?.tag, "windows-v0.1.0-beta.10")
        XCTAssertNil(UpdateSelector.newestWindows(items, installed: installed, channel: .stable))
        items.append(release("windows-v0.1.0", beta: false))
        for channel in UpdateChannel.allCases {
            XCTAssertEqual(UpdateSelector.newestWindows(items, installed: installed, channel: channel)?.tag, "windows-v0.1.0")
            XCTAssertNil(UpdateSelector.newestWindows(items, installed: try .init("0.1.0"), channel: channel))
        }
        XCTAssertEqual(UpdateSelector.newest(items, installed: installed, channel: .beta)?.tag, "v2.0.0")
    }
}

