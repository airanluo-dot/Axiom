#if os(Windows)
import Foundation
import CWindowsFiles

/// Keep drive letters and Win32 paths out of the POSIX symlink parser.
/// Use the kernel's resolved name for both sides of the scope check, including
/// short-name aliases and junctions. A new name is resolved at its parent.
package enum WindowsWorkspacePath {
    private static func canonical(_ path: String, preserveName: Bool = false) throws -> String {
        guard !path.utf16.contains(0), path.utf16.count < 32768 else {
            throw DocumentError.invalid("Invalid Windows path")
        }
        let input = Array(path.utf16) + [0]
        var buffer = [UInt16](repeating: 0, count: 32768)
        let count = input.withUnsafeBufferPointer { source in
            buffer.withUnsafeMutableBufferPointer {
                axiom_win_path(source.baseAddress, $0.baseAddress, UInt32($0.count), preserveName ? 1 : 0)
            }
        }
        guard count != 0 else { throw DocumentError.invalid("Cannot resolve Windows path: " + path) }
        return String(decoding: buffer.prefix(Int(count)), as: UTF16.self)
    }

    package static func resolve(_ path: String, root: URL?, preserveName: Bool) throws -> URL? {
        let base = try canonical(root?.path ?? FileManager.default.currentDirectoryPath)
        var name = path.replacingOccurrences(of: "/", with: "\\")
        if name.hasPrefix("\\"), name.dropFirst().prefix(2).last == ":" { name.removeFirst() }
        let drive = name.prefix(2).last == ":" && name.count >= 2
        let share = name.hasPrefix("\\\\")
        guard !name.hasPrefix("\\\\?\\"), !name.hasPrefix("\\\\.\\"),
              !share || root == nil || base.hasPrefix("\\\\"),
              !drive || name.dropFirst(2).hasPrefix("\\"),
              !name.dropFirst(drive ? 2 : 0).contains(":") else { return nil }
        if !drive && !share {
            guard !name.hasPrefix("\\") else { return nil }
            name = base + (base.hasSuffix("\\") ? "" : "\\") + name
        }
        let resolved = try canonical(name, preserveName: preserveName)
        let prefix = base.hasSuffix("\\") ? base : base + "\\"
        guard root == nil || resolved.utf16.elementsEqual(base.utf16) ||
              resolved.utf16.starts(with: prefix.utf16) else { return nil }
        return URL(fileURLWithPath: resolved)
    }
}
#endif
