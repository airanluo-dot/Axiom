import XCTest
@testable import AxiomDocument

final class SliderMetadataTests: XCTestCase {
    func testLegacySliderDecodesWithForwardLoopDefaultsAndNewFieldsRoundTrip() throws {
        let old = Data(#"{"variable":"a","minimum":-10,"maximum":10,"step":0.1,"value":1,"period":4}"#.utf8)
        let decoded = try JSONDecoder().decode(SliderConfiguration.self, from: old)
        XCTAssertEqual(decoded.resolvedMode, .loop)
        XCTAssertEqual(decoded.resolvedDirection, .forward)
        XCTAssertNil(decoded.minimumExpression)
        var document = WorkspaceDocument(blocks: [MathBlock(kind: .slider, slider: decoded)])
        document.blocks[0].slider?.minimumExpression = "-f(b)"
        document.blocks[0].slider?.maximumExpression = "f(b)"
        document.blocks[0].slider?.stepExpression = "1/n"
        document.blocks[0].slider?.animationMode = .pingPong
        document.blocks[0].slider?.animationDirection = .reverse
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(document)), document)
        let description = try XCTUnwrap(document.blocks[0].slider).sourceDescription
        XCTAssertTrue(description.contains("minimum formula: -f(b)"))
        XCTAssertTrue(description.contains("maximum formula: f(b)"))
        XCTAssertTrue(description.contains("pingPong, reverse"))
    }

    func testDynamicBoundsAreNotReplacedByStaleNumericFallbackValidation() throws {
        let dynamic = SliderConfiguration(minimum: -10, maximum: 10, value: 25,
                                          minimumExpression: "20", maximumExpression: "30")
        XCTAssertNoThrow(try dynamic.validated())
        var staticUpper = dynamic; staticUpper.maximumExpression = nil
        XCTAssertThrowsError(try staticUpper.validated())
        var empty = dynamic; empty.maximumExpression = "  \n"
        XCTAssertThrowsError(try empty.validated())
        var oversized = dynamic; oversized.stepExpression = String(repeating: "x", count: 65_537)
        XCTAssertThrowsError(try oversized.validated())
        let infiniteSpan = SliderConfiguration(minimum: -Double.greatestFiniteMagnitude,
                                              maximum: Double.greatestFiniteMagnitude, value: 0)
        XCTAssertThrowsError(try infiniteSpan.validated())
    }
}
