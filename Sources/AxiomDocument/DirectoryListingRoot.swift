import Foundation

/// Enumerate the authorized directory, but construct result paths relative to
/// the name selected by the caller. FileManager can expand a parent symlink
/// in every returned URL. Resolving the children would also erase file aliases.
package struct DirectoryListingRoot {
    let directory: URL
    package let requested: URL

    package init(directory: URL, requested: URL) {
        self.directory = directory
        self.requested = requested
    }

    init(_ directory: URL) {
        self.init(directory: directory.resolvingSymlinksInPath(), requested: directory)
    }

    func reportedURL(for item: URL, depth: Int) throws -> URL {
        let parts = item.pathComponents
        guard depth > 0, depth < parts.count else {
            throw DocumentError.invalid("Invalid directory enumeration depth")
        }
        var result = requested
        for part in parts.suffix(depth) {
            guard !part.isEmpty, part != ".", part != "..", part != "/" else {
                throw DocumentError.invalid("Invalid directory entry name")
            }
            result.appendPathComponent(part, isDirectory: false)
        }
        return result
    }

    func enumerate(recursive: Bool, keys: Set<URLResourceKey>, visit: (URL, Int) throws -> Void) throws {
        try Task.checkCancellation()
        let manager = FileManager.default
        if !recursive {
            for entry in try manager.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) {
                try Task.checkCancellation()
                try visit(entry, 1)
            }
            return
        }
        var enumerationError: Error?
        guard let entries = manager.enumerator(at: directory,
            includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles],
            errorHandler: { _, error in enumerationError = error; return false }) else {
            throw DocumentError.missing(directory.path)
        }
        while let item = entries.nextObject() {
            try Task.checkCancellation()
            guard let url = item as? URL else { throw DocumentError.invalid("Unexpected directory enumeration item") }
            try visit(url, entries.level)
        }
        if let enumerationError { throw enumerationError }
    }
}
