#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import AxiomApp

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
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: "(1, 2)".utf16.count))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(editor.writeSelection(to: pasteboard, types: [.string]))
        XCTAssertEqual(pasteboard.string(forType: .string), "(1, 2)")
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

    init(_ coordinates: [Coordinates]) {
        _ = NSApplication.shared
        host = NSHostingView(rootView: Self.content(coordinates))
        window = NSWindow(contentRect: .init(x: 80, y: 80, width: 380, height: 320),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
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
                return found
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        } while Date() < deadline
        throw NSError(domain: "NativePointReadoutTests", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "The hosted product readouts did not retain their actual coordinate strings"])
    }

    func accessibilityReadouts(stage: String) throws -> [[String: String]] {
        var pending: [Any] = [host]
        var visited: Set<ObjectIdentifier> = []
        var matches: [[String: String]] = []
        while let object = pending.popLast() {
            guard let element = object as? any NSAccessibilityProtocol else { continue }
            guard visited.insert(ObjectIdentifier(element)).inserted else { continue }
            guard visited.count <= 4096 else {
                throw NSError(domain: "NativePointReadoutTests", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "Hosted accessibility subtree exceeded its traversal budget"])
            }
            // Read all properties that XCTest's identity/title query can ask
            // for, including ordinary surrounding Form nodes.
            let identifier = element.accessibilityIdentifier()
            let label = element.accessibilityLabel()
            let title = element.accessibilityTitle()
            let value = element.accessibilityValue() as? String
            _ = element.accessibilityRole()
            if identifier == "workspace.analysis.point" {
                matches.append(["identifier": identifier ?? "", "label": label ?? "",
                                "title": title ?? "", "value": value ?? ""])
            }
            pending.append(contentsOf: element.accessibilityChildren() ?? [])
        }
        let bytes = try JSONSerialization.data(withJSONObject: ["stage": stage, "visited": visited.count,
                                                                "readouts": matches], options: [.sortedKeys])
        print("AXIOM_NATIVE_POINT_READOUT_AX " + String(decoding: bytes, as: UTF8.self))
        return matches
    }

    func close() {
        window.close()
    }
}
#endif
