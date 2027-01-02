import Foundation
import AxiomDocument
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Publish complete export bytes without turning a pre-render existence check
/// into permission to overwrite a file created while rendering was in progress.
enum ExportFileCommit {
    static func write(_ data: Data, to destination: URL, overwrite: Bool) throws {
        try Task.checkCancellation()
        if overwrite {
            try data.write(to: destination, options: .atomic)
            return
        }

        // Foundation rejects [.atomic, .withoutOverwriting]. Stage beside the
        // destination, then use an exclusive filesystem operation to publish it.
        var template = Array(destination.deletingLastPathComponent()
            .appendingPathComponent(".axiom-export-XXXXXX").path.utf8CString)
        let descriptor = template.withUnsafeMutableBufferPointer { mkstemp($0.baseAddress!) }
        guard descriptor >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno),
                          userInfo: [NSFilePathErrorKey: destination.path])
        }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        let staged = URL(fileURLWithPath: String(cString: template))
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer {
            try? handle.close()
            try? FileManager.default.removeItem(at: staged)
        }
        try handle.write(contentsOf: data)
        try Task.checkCancellation()
        let status = try staged.withUnsafeFileSystemRepresentation { source in
            try destination.withUnsafeFileSystemRepresentation { target in
                guard let source, let target else { throw CocoaError(.fileWriteInvalidFileName) }
                #if canImport(Darwin)
                // Unlike a link, exclusive rename also supports destinations
                // on removable filesystems without hard-link support.
                return renamex_np(source, target, UInt32(RENAME_EXCL))
                #else
                // The temporary file is in the same directory/filesystem.
                // link is atomic and refuses every existing directory entry.
                return link(source, target)
                #endif
            }
        }
        guard status == 0 else {
            let failure = errno
            if failure == EEXIST { throw DocumentError.exists(destination.path) }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(failure),
                          userInfo: [NSFilePathErrorKey: destination.path])
        }
    }
}
