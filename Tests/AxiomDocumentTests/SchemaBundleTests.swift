import XCTest
@testable import AxiomDocument

final class SchemaBundleTests: XCTestCase {
    func testAllPublishedSchemasAreAvailableWithoutRepositoryFiles() throws {
        for name in DocumentSchemas.Name.allCases {
            let data = try DocumentSchemas.data(for: name)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertNotNil(object["$schema"])
            XCTAssertNotNil(object["type"])
        }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: DocumentSchemas.data(for: .workspace)) as? [String: Any])
        let definitions = try XCTUnwrap(object["$defs"] as? [String: Any])
        XCTAssertNotNil(definitions["statisticalChart"])
    }
}
