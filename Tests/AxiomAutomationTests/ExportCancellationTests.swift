import Foundation
import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

/// Cancels after the real export has entered LaTeX serialization. The exporter
/// still generates its own bytes; this module only supplies a deterministic
/// cancellation point before the final filesystem write.
private struct CancelDuringExportModule: MathFunctionModule {
    let identifier = "test.cancel-during-export"
    func install(into engine: inout MathEngine) throws {
        withUnsafeCurrentTask { $0?.cancel() }
    }
}

@MainActor
final class ExportCancellationTests: XCTestCase {
    func testCancellationDuringSerializationLeavesExistingDestinationUnchanged() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("existing.tex")
        let original = Data("Existing user work must survive cancellation.\n".utf8)
        try original.write(to: destination)
        let document = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "导出时取消，保留原文件。")])
        let request = AutomationRequest(operation: "export", arguments: [
            "document": try .from(document), "format": .string("latex"),
            "destination": .string(destination.path), "overwrite": .bool(true)
        ])
        let task = Task.detached {
            try AutomationService(mathModules: [CancelDuringExportModule()]).execute(request)
        }
        do { _ = try await task.value; XCTFail("Cancelled serialization must not replace a user file") }
        catch is CancellationError { }
        XCTAssertEqual(try Data(contentsOf: destination), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["existing.tex"])
    }

    func testCancellationDuringSerializationDoesNotCreateNewOutputOrDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("nested/result.tex")
        let request = AutomationRequest(operation: "export", arguments: [
            "document": try .from(WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "draft")])),
            "format": .string("latex"), "destination": .string(destination.path)
        ])
        let task = Task.detached {
            try AutomationService(mathModules: [CancelDuringExportModule()]).execute(request)
        }
        do { _ = try await task.value; XCTFail("Cancelled serialization must not commit a new export") }
        catch is CancellationError { }
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testAlreadyCancelledExportsNeverReachTheFilesystem() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for format in ["axiom", "csv", "markdown", "latex", "mathml", "svg"] {
            let request = AutomationRequest(operation: "export", arguments: [
                "document": try .from(WorkspaceDocument()), "format": .string(format),
                "destination": .string(directory.appendingPathComponent("result." + format).path)
            ])
            let task = Task.detached {
                withUnsafeCurrentTask { $0?.cancel() }
                return try AutomationService().execute(request)
            }
            do { _ = try await task.value; XCTFail("Cancelled \(format) export returned success") }
            catch is CancellationError { }
            XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        }
    }
}
