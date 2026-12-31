import XCTest
@testable import AxiomDocument

final class WorkspaceFieldValidationTests: XCTestCase {
    private func document() -> WorkspaceDocument {
        WorkspaceDocument(blocks: [
            MathBlock(source: "2+2", style: .init(colorExpression: "rgb(1,0,0)", colorScope: .objects)),
            MathBlock(kind: .table, table: .init(columns: ["x"], rows: [["1"]], chart: .init())),
            MathBlock(kind: .image, asset: .init(name: "source.svg", mimeType: "image/svg+xml", data: Data("<svg/>".utf8))),
            MathBlock(kind: .slider, slider: .init()),
            MathBlock(kind: .plot2D, source: "x^2", interaction: .init(xTarget: "a", clickAction: "a -> a+1"))
        ], variables: ["a": 1], settings: .init(camera3D: .init(orientation: .init(x: 0, y: 0, z: 0, w: 1))),
        actionState: .init(seed: "18446744073709551615", executionIndex: "3", lastTimerElapsedMilliseconds: 12.5))
    }

    private func object() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: DocumentCodec.encode(document())) as? [String: Any])
    }

    private func assigning(_ input: Any, path: ArraySlice<String>, key: String, value: Any) -> Any {
        guard let next = path.first else {
            var object = input as! [String: Any]; object[key] = value; return object
        }
        if var object = input as? [String: Any] {
            object[next] = assigning(object[next]!, path: path.dropFirst(), key: key, value: value)
            return object
        }
        var array = input as! [Any]
        let index = Int(next)!
        array[index] = assigning(array[index], path: path.dropFirst(), key: key, value: value)
        return array
    }

    func testUnknownKeysAreRejectedAtEveryPublishedStructuredObjectIncludingNull() throws {
        let locations: [([String], String)] = [
            ([], "$"), (["blocks", "0"], "$.blocks[0]"),
            (["blocks", "0", "style"], "$.blocks[0].style"),
            (["blocks", "1", "table"], "$.blocks[1].table"),
            (["blocks", "1", "table", "chart"], "$.blocks[1].table.chart"),
            (["blocks", "2", "asset"], "$.blocks[2].asset"),
            (["blocks", "3", "slider"], "$.blocks[3].slider"),
            (["blocks", "4", "interaction"], "$.blocks[4].interaction"),
            (["settings"], "$.settings"), (["settings", "camera3D"], "$.settings.camera3D"),
            (["settings", "camera3D", "position"], "$.settings.camera3D.position"),
            (["settings", "camera3D", "target"], "$.settings.camera3D.target"),
            (["settings", "camera3D", "up"], "$.settings.camera3D.up"),
            (["settings", "camera3D", "orientation"], "$.settings.camera3D.orientation"),
            (["actionState"], "$.actionState")
        ]
        let original = try object()
        let unknownValues: [Any] = ["external source", NSNull()]
        for (path, expected) in locations {
            for value in unknownValues {
                let altered = assigning(original, path: path[...], key: "unrecognized", value: value)
                let data = try JSONSerialization.data(withJSONObject: altered)
                XCTAssertThrowsError(try DocumentCodec.decode(data), expected) { error in
                    guard case DocumentError.invalid(let message) = error else { return XCTFail("Expected explicit unknown-field rejection: \(error)") }
                    XCTAssertEqual(message, "Unknown workspace field at \(expected).unrecognized; the document was not imported.")
                }
            }
        }
        var unusual = original
        unusual["unknown.key[\"x\"]"] = NSNull()
        XCTAssertThrowsError(try DocumentCodec.decode(JSONSerialization.data(withJSONObject: unusual))) { error in
            XCTAssertTrue(error.localizedDescription.contains(#"$["unknown.key[\"x\"]"]"#))
        }
    }

    func testOpenVariablesAndKnownOptionalNullKeepExistingCodecSemantics() throws {
        var original = try object()
        original["variables"] = ["arbitrary.key": 1, "中文": 2, "space key": 3, "quote\"key": 4]
        let optional: [([String], String)] = [
            ([], "actionState"), (["settings"], "camera3D"), (["settings"], "notebookColumns"),
            (["settings"], "randomSeed"), (["blocks", "0"], "table"), (["blocks", "0"], "asset"),
            (["blocks", "0"], "slider"), (["blocks", "0"], "interaction"), (["blocks", "0"], "plotKind"),
            (["blocks", "0"], "timerInterval"), (["blocks", "0"], "column"), (["blocks", "0"], "isValueDefinition"),
            (["blocks", "0", "style"], "colorExpression"), (["blocks", "0", "style"], "colorScope"),
            (["blocks", "1", "table"], "chart"),
            (["blocks", "3", "slider"], "minimumExpression"), (["blocks", "3", "slider"], "maximumExpression"),
            (["blocks", "3", "slider"], "stepExpression"), (["blocks", "3", "slider"], "animationMode"),
            (["blocks", "3", "slider"], "animationDirection"), (["blocks", "4", "interaction"], "xTarget"),
            (["blocks", "4", "interaction"], "yTarget"), (["blocks", "4", "interaction"], "clickAction"),
            (["blocks", "4", "interaction"], "dragMode")
        ]
        var altered: Any = original
        for (path, key) in optional { altered = assigning(altered, path: path[...], key: key, value: NSNull()) }
        let data = try JSONSerialization.data(withJSONObject: altered)
        // Codable's established result is the reference for known null fields;
        // the additional field check must not impose new schema type rules.
        XCTAssertEqual(try DocumentCodec.decode(data), try JSONDecoder().decode(WorkspaceDocument.self, from: data).validated())
        XCTAssertEqual(try DocumentCodec.decode(data).variables, ["arbitrary.key": 1, "中文": 2, "space key": 3, "quote\"key": 4])
        for (path, key) in [(["settings", "camera3D"], "orientation"), (["actionState"], "lastTimerElapsedMilliseconds")] {
            let one = assigning(original, path: path[...], key: key, value: NSNull())
            let payload = try JSONSerialization.data(withJSONObject: one)
            XCTAssertEqual(try DocumentCodec.decode(payload), try JSONDecoder().decode(WorkspaceDocument.self, from: payload).validated())
        }
    }

    func testVersionTypeAndValueErrorsKeepTheirExistingPrecedence() throws {
        var future = try object(); future["schemaVersion"] = 2; future["unrecognized"] = NSNull()
        XCTAssertThrowsError(try DocumentCodec.decode(JSONSerialization.data(withJSONObject: future))) { error in
            guard case DocumentError.unsupportedVersion(2) = error else { return XCTFail("Future schema lost its original error: \(error)") }
        }
        let badType = assigning(try object(), path: ["settings"], key: "precision", value: "wrong")
        XCTAssertThrowsError(try DocumentCodec.decode(JSONSerialization.data(withJSONObject: badType))) { error in
            guard case DecodingError.typeMismatch = error else { return XCTFail("Codable type validation was replaced: \(error)") }
        }
        var badValue = try object(); badValue["unrecognized"] = NSNull()
        let invalid = assigning(badValue, path: ["settings"], key: "precision", value: 0)
        XCTAssertThrowsError(try DocumentCodec.decode(JSONSerialization.data(withJSONObject: invalid))) { error in
            XCTAssertTrue(error.localizedDescription.contains("Precision must be"))
        }
    }

    func testCancelledReadDoesNotPoisonSubsequentConcurrentFieldChecks() async throws {
        let expected = document(), data = try DocumentCodec.encode(expected)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DocumentCodec.decode(data)
        }
        do { _ = try await cancelled.value; XCTFail("A cancelled document read returned a document") }
        catch is CancellationError { }
        let results = try await withThrowingTaskGroup(of: WorkspaceDocument.self) { group in
            for _ in 0..<8 { group.addTask { try DocumentCodec.decode(data) } }
            var values: [WorkspaceDocument] = []
            for try await value in group { values.append(value) }
            return values
        }
        XCTAssertEqual(results.count, 8)
        XCTAssertTrue(results.allSatisfy { $0 == expected })
    }
}
