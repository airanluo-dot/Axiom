import Foundation

/// SwiftPM development products and a signed macOS application use different
/// resource roots. Packaged processes must never fall back to a checkout path.
public enum AxiomResourceBundle {
    public static func module(named name: String, development: () -> Bundle) -> Bundle? {
        #if os(macOS)
        if Bundle.main.bundleURL.pathExtension == "app" {
            guard let resources = Bundle.main.resourceURL else { return nil }
            return Bundle(url: resources.appendingPathComponent(name + ".bundle", isDirectory: true))
        }
        if let executable = Bundle.main.executableURL {
            let parent = executable.deletingLastPathComponent()
            let contents = parent.deletingLastPathComponent()
            if ["MacOS", "Helpers"].contains(parent.lastPathComponent),
               contents.lastPathComponent == "Contents",
               contents.deletingLastPathComponent().pathExtension == "app" {
                return Bundle(url: contents.appendingPathComponent("Resources", isDirectory: true)
                    .appendingPathComponent(name + ".bundle", isDirectory: true))
            }
        }
        #endif
        return development()
    }
}
