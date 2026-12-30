#if os(macOS)
import Testing
import UniformTypeIdentifiers
import Foundation
import CoreServices
@testable import AxiomApp

@Test func nativeIntentDocumentTypeConformsToFrameworkJSONFilter() throws {
    // A SwiftPM test host has no App Info.plist. Register the actual built app,
    // as Launch Services does on installation, before querying its declaration.
    // Do not substitute a generated test bundle or weaken the conformance check.
    let path = ProcessInfo.processInfo.environment["AXIOM_NATIVE_APP_BUNDLE"] ?? "dist/Axiom.app"
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let app = try #require(Bundle(url: url), "Build Axiom.app first or set AXIOM_NATIVE_APP_BUNDLE to its actual path.")
    #expect(app.bundleIdentifier == "io.github.airanluo-dot.Axiom")
    let executable = try #require(app.executableURL)
    #expect(FileManager.default.isExecutableFile(atPath: executable.path))
    try #require(LSRegisterURL(url as CFURL, true) == noErr)
    #expect(UTType.axiomWorkspace.conforms(to: .json))
    #expect(UTType.axiomWorkspace.conforms(to: .data))
    #expect(UTType(filenameExtension: "axiom")?.identifier == UTType.axiomWorkspace.identifier)
}
#endif
