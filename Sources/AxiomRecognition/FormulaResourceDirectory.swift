import Foundation

/// Filesystem-only policy shared by the native model loader and portable tests.
/// A pack's root may use a legitimate system/parent alias (such as /tmp on
/// Darwin). Symbolic links *inside* that root remain forbidden, including a
/// link that happens to point to another file within the same pack.
struct FormulaResourceDirectory: Sendable {
    let directory: URL
    private let components: [String]

    static func canonicalFileURL(_ url: URL) throws -> URL {
        guard url.isFileURL else {
            throw FormulaRecognitionEngineError("Formula models must be local files; remote URLs are not supported.")
        }
        // Apply the same normalization to the root and enumerated children.
        // Foundation may legitimately remove Darwin's initial /private alias.
        return url.resolvingSymlinksInPath().standardizedFileURL
    }

    init(_ url: URL) throws {
        try Task.checkCancellation()
        let canonical = try Self.canonicalFileURL(url)
        let attributes = try FileManager.default.attributesOfItem(atPath: canonical.path)
        guard (attributes[.type] as? FileAttributeType) == .typeDirectory else {
            throw FormulaRecognitionEngineError("The offline formula resource root must be a local directory.")
        }
        directory = canonical
        components = canonical.pathComponents
    }

    /// Resolve a manifest's relative name without allowing an internal link to
    /// disappear during canonicalization. attributesOfItem uses the link's own
    /// attributes; every child component is checked before reading a payload.
    func regularFile(_ relative: String) throws -> URL {
        let names = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard !names.isEmpty, names.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              !relative.utf8.contains(0) else {
            throw FormulaRecognitionEngineError("Invalid compiled formula resource path or size.")
        }
        var url = directory
        for (index, name) in names.enumerated() {
            try Task.checkCancellation()
            url.appendPathComponent(String(name))
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let type = attributes[.type] as? FileAttributeType
            guard type != .typeSymbolicLink else {
                throw FormulaRecognitionEngineError("Formula resource symlinks are not accepted.")
            }
            let expected: FileAttributeType = index == names.count - 1 ? .typeRegular : .typeDirectory
            guard type == expected else {
                throw FormulaRecognitionEngineError("Missing or wrong-type formula resource: \(relative).")
            }
        }
        _ = try relativePath(of: url)
        return url
    }

    /// This comparison is component based, never a raw textual prefix. Thus
    /// root-other/file cannot be admitted as a descendant of root.
    func relativePath(of url: URL) throws -> String {
        let child = try Self.canonicalFileURL(url).pathComponents
        guard child.count > components.count,
              Array(child.prefix(components.count)) == components else {
            throw FormulaRecognitionEngineError("Formula resource escaped its local directory.")
        }
        return child.dropFirst(components.count).joined(separator: "/")
    }

    func validateInventory(expected: Set<String>) throws {
        try Task.checkCancellation()
        guard let enumerator = FileManager.default.enumerator(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
            throw FormulaRecognitionEngineError("Cannot enumerate the offline formula resources.")
        }
        var observed: Set<String> = []
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true else {
                throw FormulaRecognitionEngineError("Formula resource symlinks are not accepted.")
            }
            if values.isRegularFile == true {
                observed.insert(try relativePath(of: url))
            }
        }
        guard observed == expected else {
            throw FormulaRecognitionEngineError("The formula resource directory contains unlisted or missing files.")
        }
    }
}
