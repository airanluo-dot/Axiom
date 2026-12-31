#if os(macOS)
import AppKit
import SwiftUI
import XCTest
#if canImport(AxiomMac)
@testable import AxiomMac
#else
@testable import AxiomApp
#endif

@MainActor
final class NativePointReadoutTests: XCTestCase {
    func testHostedPointReadoutHasNativeAXLabelValueAndSelectableCoordinates() throws {
        let probe = NativePointReadoutProbe([.init(name: "", x: "1", y: "2")])
        defer { probe.close() }
        let fields = try probe.waitForFields(["(1, 2)"])
        let field = try XCTUnwrap(fields.first)
        XCTAssertFalse(field.isEditable)
        XCTAssertTrue(field.isSelectable)
        XCTAssertTrue(field.isAccessibilityElement())
        XCTAssertEqual(field.accessibilityRole(), .staticText)
        XCTAssertTrue(field.isAccessibilityEnabled())
        XCTAssertEqual(field.accessibilityIdentifier(), "workspace.analysis.point")

        // Traverse the actual hosted accessibility subtree. A separate plain
        // field test would miss the SwiftUI/AppKit bridging present in the app.
        for index in 0..<16 {
            let nodes = try probe.accessibilityReadouts(stage: "initial-\(index)")
            XCTAssertEqual(nodes.count, 1)
            XCTAssertEqual(nodes.first?["label"], "平面点，x 等于 1，y 等于 2")
            XCTAssertEqual(nodes.first?["value"], "(1, 2)")
        }

        field.selectText(nil)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        probe.logRuntime(stage: "selected", field: field, editor: editor)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: "(1, 2)".utf16.count))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        // Ask the editor to supply both the public string representation
        // and its native text representation. AppKit may only advertise
        // NSStringPboardType for a plain-text field editor.
        let writable = editor.writablePasteboardTypes
        XCTAssertFalse(writable.isEmpty)
        XCTAssertTrue(editor.writeSelection(to: pasteboard, types: writable.contains(.string) ? writable : writable + [.string]))
        XCTAssertEqual(pasteboard.string(forType: .string), "(1, 2)")
        XCTAssertEqual(field.stringValue, "(1, 2)")
    }

    func testHostedPointReadoutCopiesAdvertisedNativeSelectionTypes() throws {
        let probe = NativePointReadoutProbe([.init(name: "", x: "1", y: "2")])
        defer { probe.close() }
        let field = try XCTUnwrap(probe.waitForFields(["(1, 2)"]).first)
        field.selectText(nil)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: "(1, 2)".utf16.count))
        let writableTypes = editor.writablePasteboardTypes
        XCTAssertFalse(writableTypes.isEmpty)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let written = editor.writeSelection(to: pasteboard, types: writableTypes)
        let standardString = pasteboard.string(forType: .string)
        let legacyString = pasteboard.string(forType: .init("NSStringPboardType"))
        let objects = pasteboard.readObjects(forClasses: [NSString.self], options: nil) as? [String]
        probe.record([
            "stage": "advertised-native-selection",
            "processID": ProcessInfo.processInfo.processIdentifier,
            "editorString": editor.string,
            "selection": NSStringFromRange(editor.selectedRange()),
            "advertisedTypes": writableTypes.map(\.rawValue),
            "pasteboardTypes": pasteboard.types?.map(\.rawValue) ?? [],
            "writeSucceeded": written,
            "standardString": standardString as Any? ?? NSNull(),
            "legacyString": legacyString as Any? ?? NSNull(),
            "stringObjects": objects as Any? ?? NSNull()
        ], marker: "AXIOM_NATIVE_POINT_SELECTION")
        XCTAssertTrue(written)
        XCTAssertEqual(standardString, "(1, 2)")
        XCTAssertEqual(objects, ["(1, 2)"])
        XCTAssertEqual(field.stringValue, "(1, 2)")
    }

    func testHostedPointReadoutPreservesUpdatedNamesSignedZeroAndFullPrecision() throws {
        let probe = NativePointReadoutProbe([.init(name: "", x: "1", y: "2")])
        defer { probe.close() }
        _ = try probe.waitForFields(["(1, 2)"])
        let precision = "1." + String(repeating: "12345678901234567890", count: 6)
        let first = "[2][1]  (\(precision), -0)"
        let second = "[3]  (-4.5, 0.0000000000000000000000001)"
        probe.replace([
            .init(name: "[2][1]", x: precision, y: "-0"),
            .init(name: "[3]", x: "-4.5", y: "0.0000000000000000000000001")
        ])
        let fields = try probe.waitForFields([first, second])
        XCTAssertEqual(fields.count, 2)
        for field in fields {
            XCTAssertFalse(field.isEditable)
            XCTAssertTrue(field.isSelectable)
            XCTAssertEqual(field.maximumNumberOfLines, 0)
        }
        for index in 0..<16 {
            let nodes = try probe.accessibilityReadouts(stage: "updated-\(index)")
            XCTAssertEqual(nodes.count, 2)
            XCTAssertEqual(Set(nodes.compactMap { $0["value"] }), Set([first, second]))
            XCTAssertEqual(Set(nodes.compactMap { $0["label"] }), Set([
                "平面点[2][1]，x 等于 \(precision)，y 等于 -0",
                "平面点[3]，x 等于 -4.5，y 等于 0.0000000000000000000000001"
            ]))
            XCTAssertFalse(nodes.contains { $0["label"] == "平面点，x 等于 1，y 等于 2" })
        }
    }
}

@MainActor
private final class NativePointReadoutProbe {
    struct Coordinates {
        let name: String
        let x: String
        let y: String
    }

    let host: NSHostingView<AnyView>
    let window: NSWindow
    private var coordinateFields: [NSTextField] = []

    init(_ coordinates: [Coordinates]) {
        let application = NSApplication.shared
        // A diagnostic-only launch comparison. This flag changes the probe's
        // ordinary AppKit lifecycle, never product code or expected assertions.
        if ProcessInfo.processInfo.environment["AXIOM_POINT_PROBE_COMPLETE_APP_LAUNCH"] == "1" {
            application.setActivationPolicy(.regular)
            application.finishLaunching()
            application.activate()
        }
        host = NSHostingView(rootView: Self.content(coordinates))
        window = NSWindow(contentRect: .init(x: 80, y: 80, width: 380, height: 320),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        if ProcessInfo.processInfo.environment["AXIOM_POINT_PROBE_COMPLETE_APP_LAUNCH"] == "1" {
            // AppKit normally does this in NSApplication.run. Let the real
            // window/layout events finish; do not manufacture AX children.
            let deadline = Date().addingTimeInterval(0.25)
            repeat {
                while let event = application.nextEvent(matching: .any, until: Date(),
                                                        inMode: .default, dequeue: true) {
                    application.sendEvent(event)
                }
                application.updateWindows()
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            } while Date() < deadline
        }
        logRuntime(stage: "window-created")
    }

    private static func content(_ coordinates: [Coordinates]) -> AnyView {
        AnyView(Form {
            Section("数学信息") {
                ForEach(Array(coordinates.enumerated()), id: \.offset) { _, point in
                    NativePointCoordinateReadout(name: point.name, x: point.x, y: point.y)
                }
            }
        }.formStyle(.grouped))
    }

    func replace(_ coordinates: [Coordinates]) {
        host.rootView = Self.content(coordinates)
    }

    func waitForFields(_ expected: [String]) throws -> [NSTextField] {
        let deadline = Date().addingTimeInterval(3)
        repeat {
            host.layoutSubtreeIfNeeded()
            var pending = [host as NSView]
            var found: [NSTextField] = []
            while let view = pending.popLast() {
                if let field = view as? NSTextField,
                   field.accessibilityIdentifier() == "workspace.analysis.point" {
                    found.append(field)
                }
                pending.append(contentsOf: view.subviews)
            }
            if found.count == expected.count && Set(found.map(\.stringValue)) == Set(expected) {
                coordinateFields = found
                window.displayIfNeeded()
                NSApplication.shared.updateWindows()
                for field in found { logRuntime(stage: "field-ready", field: field) }
                return found
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        } while Date() < deadline
        throw NSError(domain: "NativePointReadoutTests", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "The hosted product readouts did not retain their actual coordinate strings"])
    }

    // AppKit can place forwarding proxies in its AX arrays. Swift typed
    // iteration traps when a proxy does not declare the expected protocol.
    // Request only public, object-valued AX getters. Read NSArray entries
    // individually so forwarding objects remain part of the actual tree.
    private func property(_ name: String, of object: any NSObjectProtocol) -> AnyObject? {
        let getter = NSSelectorFromString(name)
        guard object.responds(to: getter) else { return nil }
        return object.perform(getter)?.takeUnretainedValue()
    }

    private func children(_ name: String, of object: any NSObjectProtocol) -> [Any] {
        guard let items = property(name, of: object) as? NSArray else { return [] }
        return (0..<items.count).map { items.object(at: $0) }
    }

    func accessibilityReadouts(stage: String) throws -> [[String: String]] {
        // NSHostingView can be ignored in the accessibility hierarchy.
        // Start from its real window so AppKit can expose unignored children.
        // Never substitute NSView.subviews for an accessibility observation.
        var pending: [Any] = [window, host]
        // SwiftUI can expose accessibility elements by screen position even
        // when the hosting view reports no directly enumerable children.
        // Use the views only for geometry. Every additional node must be
        // returned by a public accessibility API, never by NSView.hitTest.
        var locations: [[String: String]] = []
        for field in coordinateFields where field.window === window && !field.isHiddenOrHasHiddenAncestor {
            let rect = window.convertToScreen(field.convert(field.bounds, to: nil))
            guard rect.width > 0, rect.height > 0 else { continue }
            let point = NSPoint(x: rect.midX, y: rect.midY)
            let hit = host.accessibilityHitTest(point)
            let parent = field.accessibilityParent()
            locations.append(["frame": NSStringFromRect(rect),
                              "hit": hit.map { String(describing: type(of: $0)) } ?? "",
                              "parent": parent.map { String(describing: type(of: $0)) } ?? ""])
            if let hit { pending.append(hit) }
            // The immediate AX parent can be a SwiftUI group rather than
            // the hosting view. It must expose its own children for a match.
            if let parent, (parent as AnyObject) !== field { pending.append(parent) }
        }
        var nodes: [[String: String]] = []
        var visited: Set<ObjectIdentifier> = []
        var matches: [[String: String]] = []
        while let object = pending.popLast() {
            guard let element = object as? any NSObjectProtocol else { continue }
            guard visited.insert(ObjectIdentifier(element)).inserted else { continue }
            guard visited.count <= 4096 else {
                throw NSError(domain: "NativePointReadoutTests", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "Hosted accessibility subtree exceeded its traversal budget"])
            }
            // Read all properties that XCTest's identity/title query can ask
            // for, including ordinary surrounding Form nodes.
            let identifier = property("accessibilityIdentifier", of: element) as? String
            let label = property("accessibilityLabel", of: element) as? String
            let title = property("accessibilityTitle", of: element) as? String
            let value = property("accessibilityValue", of: element) as? String
            let role = property("accessibilityRole", of: element) as? String
            if nodes.count < 64 {
                nodes.append(["class": String(describing: type(of: element)),
                              "role": role ?? "", "identifier": identifier ?? ""])
            }
            if identifier == "workspace.analysis.point" {
                matches.append(["identifier": identifier ?? "", "label": label ?? "",
                                "title": title ?? "", "value": value ?? ""])
            }
            pending.append(contentsOf: children("accessibilityChildren", of: element))
            pending.append(contentsOf: children("accessibilityChildrenInNavigationOrder", of: element))
        }
        record(["stage": stage, "visited": visited.count, "nodes": nodes,
                "screenQueries": locations, "readouts": matches],
               marker: "AXIOM_NATIVE_POINT_READOUT_AX")
        return matches
    }

    func logRuntime(stage: String, field: NSTextField? = nil, editor: NSTextView? = nil) {
        let pasteboard = NSPasteboard.withUniqueName()
        let control = "Axiom native point pasteboard control"
        pasteboard.declareTypes([.string], owner: nil)
        let controlWrite = pasteboard.setString(control, forType: .string)
        let record: [String: Any] = [
            "stage": stage,
            "processID": ProcessInfo.processInfo.processIdentifier,
            "applicationRunning": NSApplication.shared.isRunning,
            "applicationActive": NSApplication.shared.isActive,
            "activationPolicy": NSApplication.shared.activationPolicy().rawValue,
            "completedLaunchRequested": ProcessInfo.processInfo.environment["AXIOM_POINT_PROBE_COMPLETE_APP_LAUNCH"] == "1",
            "windowVisible": window.isVisible,
            "windowKey": window.isKeyWindow,
            "windowOcclusionVisible": window.occlusionState.contains(.visible),
            "hostFrame": NSStringFromRect(host.frame),
            "hostAXChildren": children("accessibilityChildren", of: host).count,
            "windowAXChildren": children("accessibilityChildren", of: window).count,
            "fieldFrame": field.map { NSStringFromRect($0.frame) } ?? "",
            "fieldHidden": field?.isHiddenOrHasHiddenAncestor ?? false,
            "fieldAXElement": field?.isAccessibilityElement() ?? false,
            "fieldAXRole": field?.accessibilityRole()?.rawValue ?? "",
            "fieldAXLabel": field?.accessibilityLabel() ?? "",
            "fieldAXValue": field?.accessibilityValue() as? String ?? "",
            "fieldString": field?.stringValue ?? "",
            "editorString": editor?.string ?? "",
            "editorSelection": editor.map { NSStringFromRange($0.selectedRange()) } ?? "",
            "editorTypes": editor?.writablePasteboardTypes.map(\.rawValue) ?? [],
            "pasteboardDirectWrite": controlWrite,
            "pasteboardDirectRead": pasteboard.string(forType: .string) ?? ""
        ]
        self.record(record, marker: "AXIOM_NATIVE_POINT_HOST")
        pasteboard.releaseGlobally()
    }

    func record(_ value: [String: Any], marker: String) {
        do {
            var observed = value
            observed["recordKind"] = marker
            observed["processID"] = ProcessInfo.processInfo.processIdentifier
            observed["processName"] = ProcessInfo.processInfo.processName
            observed["bundleIdentifier"] = Bundle.main.bundleIdentifier ?? ""
            observed["bundlePath"] = Bundle.main.bundleURL.path
            observed["executablePath"] = Bundle.main.executableURL?.path ?? ""
            let data = try JSONSerialization.data(withJSONObject: observed, options: [.sortedKeys])
            print(marker + " " + String(decoding: data, as: UTF8.self))
            if let directory = ProcessInfo.processInfo.environment["AXIOM_POINT_PROBE_LOG_DIRECTORY"] {
                let root = URL(fileURLWithPath: directory, isDirectory: true)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                let file = root.appendingPathComponent(
                    "\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString).json")
                try data.write(to: file, options: .atomic)
            }
        } catch {
            XCTFail("The actual native point observation could not be retained: \(error)")
        }
    }

    func close() {
        window.close()
    }
}
#endif
