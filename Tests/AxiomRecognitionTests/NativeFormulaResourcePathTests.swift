#if os(macOS) && arch(arm64)
import Foundation
import Testing
@testable import AxiomRecognition

/// Validate a real copied pack through both Darwin aliases, without loading or
/// invoking Core ML. The existing inference and corruption tests remain intact.
@Test func nativeFormulaResourcePackRetainsHashesAcrossPrivateTmpAlias() throws {
    let source = try #require(ProcessInfo.processInfo.environment["AXIOM_FORMULA_MODEL_DIRECTORY"])
    let output = try #require(ProcessInfo.processInfo.environment["AXIOM_FORMULA_RESULT_OUTPUT"])
    let manager = FileManager.default
    let name = "axiom-formula-pack-alias-" + UUID().uuidString
    let physical = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(name, isDirectory: true)
    let alias = URL(fileURLWithPath: "/tmp", isDirectory: true).appendingPathComponent(name, isDirectory: true)
    defer { try? manager.removeItem(at: physical) }
    try manager.copyItem(at: URL(fileURLWithPath: source, isDirectory: true), to: physical)
    let first = try FormulaModelResources(directory: physical)
    let second = try FormulaModelResources(directory: alias)
    #expect(first.directory.pathComponents == second.directory.pathComponents)
    #expect(first.configuration.model == FormulaModelIdentity.name)
    #expect(second.configuration.model == FormulaModelIdentity.name)

    let unknown = physical.appendingPathComponent("unlisted-control.txt")
    try Data("unknown control".utf8).write(to: unknown)
    var unknownDiagnostic = "not-rejected"
    do {
        _ = try FormulaModelResources(directory: alias)
        Issue.record("A valid aliased pack with an unlisted file was accepted.")
    } catch let error as FormulaRecognitionEngineError {
        unknownDiagnostic = error.message
        #expect(error.message.contains("unlisted or missing files"))
    }
    try manager.removeItem(at: unknown)
    let link = physical.appendingPathComponent("internal-link-control")
    try manager.createSymbolicLink(at: link, withDestinationURL: physical.appendingPathComponent("tokens.txt"))
    var symlinkDiagnostic = "not-rejected"
    do {
        _ = try FormulaModelResources(directory: alias)
        Issue.record("An internal pack symlink was accepted through the root alias.")
    } catch let error as FormulaRecognitionEngineError {
        symlinkDiagnostic = error.message
        #expect(error.message.contains("symlinks are not accepted"))
    }
    let receipt = [
        "scope": "Actual pinned compiled pack validation only; no CoreML prediction or physical UI acceptance.",
        "physicalRoot": physical.path, "aliasRoot": alias.path,
        "canonicalPhysicalRoot": first.directory.path, "canonicalAliasRoot": second.directory.path,
        "unlistedFileDiagnostic": unknownDiagnostic, "internalSymlinkDiagnostic": symlinkDiagnostic,
        "modelRevision": FormulaModelIdentity.revision, "modelLockSHA256": FormulaModelIdentity.lockSHA256
    ]
    let directory = URL(fileURLWithPath: output, isDirectory: true)
    try manager.createDirectory(at: directory, withIntermediateDirectories: true)
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    try encoder.encode(receipt).write(to: directory.appendingPathComponent("resource-private-tmp-alias.json"), options: .atomic)
}
#endif
