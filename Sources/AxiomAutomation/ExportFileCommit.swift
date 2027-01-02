import Foundation
import AxiomDocument
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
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
        #if os(Windows)
        try writeNewFileOnWindows(data, to: destination)
        #elseif canImport(Darwin) || canImport(Glibc)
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
        #else
        throw CocoaError(.featureUnsupported, userInfo: [NSFilePathErrorKey: destination.path])
        #endif
    }

    #if os(Windows)
    private static func writeNewFileOnWindows(_ data: Data, to destination: URL) throws {
        let staged = destination.deletingLastPathComponent()
            .appendingPathComponent(".axiom-export-" + UUID().uuidString)
        let stagedPath = try windowsPath(staged), targetPath = try windowsPath(destination)
        // CREATE_NEW owns the temporary entry only on success. Do not truncate
        // an existing entry or remove somebody else's file on a name collision.
        let created: HANDLE? = CreateFileW(stagedPath, GENERIC_WRITE, 0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nil)
        guard let handle = created, handle != INVALID_HANDLE_VALUE else { throw windowsError(GetLastError(), at: staged) }
        var isOpen = true
        defer {
            if isOpen { _ = CloseHandle(handle) }
            _ = DeleteFileW(stagedPath)
        }

        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < buffer.count {
                try Task.checkCancellation()
                let count = DWORD(min(buffer.count - offset, 1024 * 1024))
                var written: DWORD = 0
                guard WriteFile(handle, buffer.baseAddress!.advanced(by: offset), count, &written, nil) else {
                    throw windowsError(GetLastError(), at: staged)
                }
                guard written > 0 else { throw windowsError(DWORD(ERROR_WRITE_FAULT), at: staged) }
                offset += Int(written)
            }
        }
        guard FlushFileBuffers(handle) else { throw windowsError(GetLastError(), at: staged) }
        guard CloseHandle(handle) else { throw windowsError(GetLastError(), at: staged) }
        isOpen = false

        try Task.checkCancellation()
        // Same-directory rename only: no REPLACE_EXISTING, COPY_ALLOWED or
        // delete-and-retry fallback. A new file or reparse point blocks commit.
        guard MoveFileExW(stagedPath, targetPath, DWORD(MOVEFILE_WRITE_THROUGH)) else {
            let failure = GetLastError()
            if failure == DWORD(ERROR_FILE_EXISTS) || failure == DWORD(ERROR_ALREADY_EXISTS) {
                throw DocumentError.exists(destination.path)
            }
            throw windowsError(failure, at: destination)
        }
    }

    /// Win32 APIs need native UTF-16 paths, including UNC and long paths. This
    /// normalizes the path spelling without resolving an existing target link.
    private static func windowsPath(_ url: URL) throws -> [WCHAR] {
        let path = try windowsFileSystemPath(url)
        let input = Array(path.utf16) + [0]
        let required = GetFullPathNameW(input, 0, nil, nil)
        guard required > 0 else { throw windowsError(GetLastError(), at: url) }
        var buffer = [WCHAR](repeating: 0, count: Int(required))
        let count = GetFullPathNameW(input, required, &buffer, nil)
        guard count > 0 else { throw windowsError(GetLastError(), at: url) }
        guard count < required else { throw windowsError(DWORD(ERROR_INSUFFICIENT_BUFFER), at: url) }
        var fullPath = String(decoding: buffer.prefix(Int(count)), as: UTF16.self)
        if !fullPath.hasPrefix(#"\\?\"#) {
            fullPath = fullPath.hasPrefix(#"\\"#)
                ? #"\\?\UNC\"# + String(fullPath.dropFirst(2))
                : #"\\?\"# + fullPath
        }
        return Array(fullPath.utf16) + [0]
    }

    private static func windowsError(_ code: DWORD, at url: URL) -> NSError {
        NSError(domain: "NSWin32ErrorDomain", code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
    }
    #endif

    /// Foundation 6.2's Windows filesystem representation removes the slash
    /// before a drive letter, but neither it nor URL.path includes a file URL's
    /// authority host. Preserve that host for file://server/share URLs as well
    /// as the hostless file:////server/share form used for native UNC paths.
    /// Kept portable so path conversion can be checked without calling Win32.
    static func windowsFileSystemPath(_ url: URL) throws -> String {
        let absolute = url.absoluteURL
        guard absolute.isFileURL,
              let native = absolute.withUnsafeFileSystemRepresentation({ $0.map { String(cString: $0) } }) else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: url.path])
        }
        var path = native.replacingOccurrences(of: "/", with: "\\")
        if let host = absolute.host(percentEncoded: false), !host.isEmpty, host.lowercased() != "localhost" {
            guard !host.contains("/"), !host.contains("\\"), !host.utf16.contains(0) else {
                throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: url.path])
            }
            path = "\\\\" + host + (path.hasPrefix("\\") ? path : "\\" + path)
        } else {
            // A POSIX host exposes /C:/ in portable conversion tests; some
            // Foundation URL bridges do too. Only remove a real drive prefix.
            let prefix = Array(path.utf16.prefix(4))
            if prefix.count == 4, prefix[0] == 92, prefix[2] == 58, prefix[3] == 92,
               (prefix[1] >= 65 && prefix[1] <= 90) || (prefix[1] >= 97 && prefix[1] <= 122) {
                path.removeFirst()
            }
        }
        guard !path.isEmpty, !path.utf16.contains(0) else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: url.path])
        }
        return path
    }
}
