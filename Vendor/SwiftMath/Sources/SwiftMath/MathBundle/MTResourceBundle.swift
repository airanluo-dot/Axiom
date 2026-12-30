// Axiom local adapter for SwiftMath 1.8.1, distributed under the MIT license.
// See README.axiom.md and Patches/ for the pinned upstream and patch provenance.
import Foundation

enum MTResourceBundle {
    static let bundle: Bundle = {
        if let packaged = packagedBundle(resourceURL: Bundle.main.resourceURL,
                                         executableURL: Bundle.main.executableURL) {
            return packaged
        }
        if isPackagedApplication(bundleURL: Bundle.main.bundleURL,
                                 executableURL: Bundle.main.executableURL) {
            fatalError("The application is missing Contents/Resources/SwiftMath_SwiftMath.bundle/mathFonts.bundle")
        }
        // SwiftPM's accessor is evaluated only for a development/test layout.
        // Packaged applications and relocated helpers use Contents/Resources.
        return Bundle.module
    }()

    static func isPackagedApplication(bundleURL: URL?, executableURL: URL?) -> Bool {
        if bundleURL?.pathExtension.lowercased() == "app" { return true }
        guard let executableURL = executableURL else { return false }
        let directory = executableURL.deletingLastPathComponent()
        let contents = directory.deletingLastPathComponent()
        return ["MacOS", "Helpers"].contains(directory.lastPathComponent)
            && contents.lastPathComponent == "Contents"
            && contents.deletingLastPathComponent().pathExtension.lowercased() == "app"
    }

    static func packagedBundle(resourceURL: URL?, executableURL: URL?) -> Bundle? {
        let name = "SwiftMath_SwiftMath.bundle"
        var candidates = [URL]()
        if let resourceURL = resourceURL {
            candidates.append(resourceURL.appendingPathComponent(name, isDirectory: true))
        }
        if let executableURL = executableURL {
            let executableDirectory = executableURL.deletingLastPathComponent()
            let contents = executableDirectory.deletingLastPathComponent()
            if ["MacOS", "Helpers"].contains(executableDirectory.lastPathComponent),
               contents.lastPathComponent == "Contents" {
                candidates.append(contents.appendingPathComponent("Resources", isDirectory: true)
                    .appendingPathComponent(name, isDirectory: true))
            }
        }
        for candidate in candidates {
            if let bundle = Bundle(url: candidate),
               bundle.url(forResource: "mathFonts", withExtension: "bundle") != nil {
                return bundle
            }
        }
        return nil
    }
}
