import Foundation

/// Opt-in native diagnostics written synchronously before/after framework
/// boundaries. A trap cannot run a catch/defer block; the last complete event
/// therefore identifies the call that had actually started. No transcript,
/// image, pen sample, or resource path is sent to stderr.
enum RecognitionTrace {
    private static let enabled = ProcessInfo.processInfo.environment["AXIOM_RECOGNITION_DIAGNOSTICS"] == "1"
    private static let lock = NSLock()

    private struct Event: Encodable {
        var stage: String
        var state: String
        var processID: Int32
        var uptimeSeconds: Double
        var mainThread: Bool
        var mainBundleIdentifier: String?
        var details: [String: String]
    }

    static func emit(_ stage: String, _ state: String, details: [String: String] = [:]) {
        guard enabled else { return }
        let event = Event(stage: stage, state: state, processID: ProcessInfo.processInfo.processIdentifier,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime, mainThread: Thread.isMainThread,
            mainBundleIdentifier: Bundle.main.bundleIdentifier, details: details)
        lock.lock()
        defer { lock.unlock() }
        guard let json = try? JSONEncoder().encode(event) else { return }
        var line = Data("AXIOM_RECOGNITION_TRACE ".utf8)
        line.append(json)
        line.append(10)
        try? FileHandle.standardError.write(contentsOf: line)
    }
}
