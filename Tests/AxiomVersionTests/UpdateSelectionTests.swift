import Foundation
import XCTest
@testable import AxiomVersion

final class UpdateSelectionTests: XCTestCase {
    private func candidate(_ tag: String, prerelease: Bool = true) throws -> ReleaseCandidate {
        .init(tag: tag, prerelease: prerelease,
              url: try XCTUnwrap(URL(string: "https://github.com/airanluo-dot/Axiom/releases")))
    }

    func testBetaOffersOnlyPublishedBetaOrStableSyntax() throws {
        let installed = try SemanticVersion("v0.1.0-beta.1")
        for tag in ["v0.2.0-rc.1", "v1.0.0-alpha.1", "v0.2.0-beta", "v0.2.0-beta.0",
                    "v0.3.0-beta.plus", "v5.0.0-beta.1.test", "v2.0.0-beta.01", "v1.0.0-DEV"] {
            XCTAssertNil(UpdateSelector.newest([try candidate(tag)], installed: installed, channel: .beta), tag)
        }
    }

    func testStableSelectionAndNewCoreResetAreIndependentOfListingOrder() throws {
        let installed = try SemanticVersion("v0.1.0-beta.11")
        let candidates = try [candidate("v0.1.0-beta.12"), candidate("v0.1.0", prerelease: false),
                              candidate("v0.2.0-beta.1"), candidate("v1.0.0-beta.5", prerelease: false),
                              candidate("v1.1.0", prerelease: true), candidate("v0.2.0-beta.0")]
        for order in [candidates, Array(candidates.reversed())] {
            XCTAssertEqual(UpdateSelector.newest(order, installed: installed, channel: .stable)?.tag, "v0.1.0")
            XCTAssertEqual(UpdateSelector.newest(order, installed: installed, channel: .beta)?.tag, "v0.2.0-beta.1")
            XCTAssertNil(UpdateSelector.newest(order, installed: try .init("v0.2.0"), channel: .beta))
        }
    }

    func testNumericBetaComparisonDoesNotOverflowMachineIntegers() throws {
        let digits = String(repeating: "9", count: 90)
        let next = "v0.1.0-beta.1" + String(repeating: "0", count: 90)
        let installed = try SemanticVersion("v0.1.0-beta." + digits)
        XCTAssertEqual(UpdateSelector.newest([try candidate(next)], installed: installed, channel: .beta)?.tag, next)
    }
}
