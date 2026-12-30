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
        XCTAssertEqual(version.tag, "v" + version.semver)
    }
}

