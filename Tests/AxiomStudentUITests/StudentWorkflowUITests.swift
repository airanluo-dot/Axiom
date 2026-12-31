import AppKit
import CryptoKit
import XCTest
import XCUIAutomation

/// An out-of-process UI test. This target does not import the product engine,
/// create a workspace JSON, call an automation operation, or inject answers.
final class StudentWorkflowUITests: XCTestCase {
    private struct WorkflowFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    @MainActor private final class EvidenceState {
        var testDocumentIsOpen = false
    }

    @MainActor
    func testTypedCurvesIntersectionsSaveAndReopen() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        // XCTest writes only within its own standard temporary directory.
        // The runner exports byte-preserving evidence through XCTAttachment.
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("AxiomStudentUI-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: output.appendingPathComponent("Documents", isDirectory: true),
                                                withIntermediateDirectories: true)
        let appURL = try directory(environment["AXIOM_UI_APP_PATH"], name: "AXIOM_UI_APP_PATH")
        let document = output.appendingPathComponent("Documents/StudentWorkflow.axiom")
        try require(!FileManager.default.fileExists(atPath: document.path), "Refusing to replace an existing test document")
        try require(FileManager.default.fileExists(atPath: document.deletingLastPathComponent().path), "The test-owned Documents directory is missing")
        let app = XCUIApplication(url: appURL)
        let evidence = EvidenceState()
        // Argument-domain preferences do not rewrite the user's defaults. The
        // product strings remain Chinese; system Open/Save buttons use English.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-appearance", "light", "-localAIEnabled", "NO"]
        // XCTest also runs teardown after framework-level interaction failures
        // that do not arrive as a Swift Error in the catch below.
        let retainFinalState: @Sendable () async throws -> Void = { @MainActor [app, output, evidence] in
            defer { if app.state != .notRunning { app.terminate() } }
            if app.state != .notRunning {
                if evidence.testDocumentIsOpen && app.windows.count > 0 {
                    let screenshot = app.screenshot()
                    try? screenshot.pngRepresentation.write(to: output.appendingPathComponent("99-final-ui-state.png"), options: .atomic)
                    try? app.debugDescription.write(to: output.appendingPathComponent("99-final-ui-state-accessibility.txt"), atomically: true, encoding: .utf8)
                    XCTContext.runActivity(named: "Retain final actual UI state") { activity in
                        let attachment = XCTAttachment(screenshot: screenshot)
                        attachment.name = "99-final-ui-state"; attachment.lifetime = .keepAlways
                        activity.add(attachment)
                    }
                }
            }
            try Self.attachEvidence(from: output)
        }
        addTeardownBlock(retainFinalState)
        var receipt: [String: Any] = [
            "schemaVersion": 1, "test": "testTypedCurvesIntersectionsSaveAndReopen",
            "appPath": appURL.path, "documentPath": document.path,
            "evidenceTransport": "XCTAttachment", "evidenceDirectory": output.path,
            "inputMethod": "visible native formula source editor; synthesized keyboard events",
            "expressions": ["y=(x²−4)/2", "y=x+2"],
            "nativeUIExecuted": false, "status": "running",
            "physicalMacAcceptance": "pending", "fullVisualReview": "pending"
        ]
        let receiptURL = output.appendingPathComponent("UIResults.json")
        do {
            receipt["currentStep"] = "launch"
            try write(receipt, to: receiptURL)
            app.launch()
            try require(app.wait(for: .runningForeground, timeout: 30), "Packaged app did not become foreground")
            receipt["nativeUIExecuted"] = true
            receipt["currentStep"] = "new"
            try write(receipt, to: receiptURL)
            // NSOpenPanel also publishes a Touch Bar containing buttons with
            // the same titles. Query the actual window and control identifiers.
            let panel = app.windows["open-panel"].firstMatch
            let workspace = element("workspace.insert", app)
            if panel.waitForExistence(timeout: 4) {
                let newDocument = panel.buttons["NewDocumentButton"].firstMatch
                try require(newDocument.waitForExistence(timeout: 10) && newDocument.isHittable,
                            "The opening NSOpenPanel has no visible New Document control")
                newDocument.click()
                try wait(panel, predicate: "exists == false", message: "The New Document control did not dismiss the Open panel")
                receipt["newDocumentCommand"] = "NSOpenPanel.NewDocumentButton"
            } else if workspace.exists {
                try require(app.windows.buttons["新建表达式"].firstMatch.exists,
                            "Use a clean authorized GUI profile; an existing nonempty document was restored")
                receipt["newDocumentCommand"] = "empty-application-window"
            } else {
                app.typeKey("n", modifierFlags: .command)
                receipt["newDocumentCommand"] = "command-n"
            }
            try require(workspace.waitForExistence(timeout: 20), "The native New command did not create a workspace")
            try require(app.windows.buttons["新建表达式"].firstMatch.waitForExistence(timeout: 10),
                        "The test requires a new, empty workspace")
            evidence.testDocumentIsOpen = true
            receipt["currentStep"] = "input"
            try write(receipt, to: receiptURL)
            try capture("00-empty-workspace", app: app, output: output)
            try addPlot(title: "学生抛物线", source: "y=(x²−4)/2", app: app)
            try addPlot(title: "学生直线", source: "y=x+2", app: app)
            try selectBlock("学生抛物线", source: "y=(x²−4)/2", app: app)
            try verifyIntersections(app: app)
            try capture("01-entered-curves-and-intersections", app: app, output: output)
            let before = try inspectCanvas("02-canvas-before-save", app: app, output: output)
            receipt["beforeSaveCanvas"] = before
            receipt["intersectionLabelsBeforeSave"] = intersectionLabels(app)
            try write(receipt, to: receiptURL)

            receipt["currentStep"] = "save"
            try write(receipt, to: receiptURL)
            try save(document, app: app, output: output)
            let savedBytes = try Data(contentsOf: document)
            receipt["savedDocumentSHA256"] = digest(savedBytes)
            app.typeKey("w", modifierFlags: .command)
            try wait(element("workspace.plot2d.canvas", app), predicate: "exists == false", message: "Close did not dismiss the saved document")
            receipt["currentStep"] = "reopen"
            try write(receipt, to: receiptURL)
            try open(document, app: app, output: output)
            try show2D(app)
            try selectBlock("学生直线", source: "y=x+2", app: app)
            try selectBlock("学生抛物线", source: "y=(x²−4)/2", app: app)
            try verifyIntersections(app: app)
            try capture("05-reopened-curves-and-intersections", app: app, output: output)
            let after = try inspectCanvas("06-canvas-after-reopen", app: app, output: output)
            receipt["afterReopenCanvas"] = after
            receipt["intersectionLabelsAfterReopen"] = intersectionLabels(app)
            // A raw PNG equality is recorded, not confused with semantic curve
            // verification: hover markers/window rasterization can differ.
            receipt["canvasPNGHashesEqual"] = before["pngSHA256"] as? String == after["pngSHA256"] as? String
            try require(before["pixelWidth"] as? Int == after["pixelWidth"] as? Int &&
                        before["pixelHeight"] as? Int == after["pixelHeight"] as? Int,
                        "Reopened Canvas dimensions changed; retain both images for diagnosis")
            app.typeKey("s", modifierFlags: .command)
            try require(try Data(contentsOf: document) == savedBytes, "Opening and reading source editors rewrote the saved document")
            receipt["reopenedDocumentSHA256"] = digest(try Data(contentsOf: document))
            receipt["currentStep"] = "complete"
            receipt["status"] = "passed"
            receipt["completedSteps"] = ["new", "type-two-formulas", "draw-two-curves", "show-exact-intersections",
                                          "system-save-panel", "close", "system-open-panel", "read-both-editors",
                                          "recheck-intersections-and-canvas", "preserve-file-bytes"]
            try write(receipt, to: receiptURL)
            app.typeKey("w", modifierFlags: .command)
        } catch {
            receipt["status"] = "failed"
            receipt["error"] = String(describing: error)
            if evidence.testDocumentIsOpen && app.state != .notRunning { try? capture("failure", app: app, output: output) }
            try? write(receipt, to: receiptURL)
            throw error
        }
    }

    @MainActor
    private func addPlot(title: String, source: String, app: XCUIApplication) throws {
        element("workspace.insert", app).click()
        let item = app.menuItems["二维图像"].firstMatch
        try require(item.waitForExistence(timeout: 10), "The visible Insert menu has no 2D graph item")
        item.click()
        let titleField = app.textFields["workspace.block.title"].firstMatch
        try require(titleField.waitForExistence(timeout: 10), "Inserted graph has no visible title field")
        replace(titleField, with: title)
        let editor = try sourceEditor(app)
        replace(editor, with: source)
        try wait(editor, predicate: "value == %@", argument: source, message: "Native editor did not retain the typed Unicode expression")
        titleField.click()
    }

    @MainActor
    private func selectBlock(_ title: String, source: String, app: XCUIApplication) throws {
        let row = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "workspace.block.row.", title)).firstMatch
        try require(row.waitForExistence(timeout: 10), "Saved sidebar block is missing: \(title)")
        row.click()
        let editor = try sourceEditor(app)
        try wait(editor, predicate: "value == %@", argument: source, message: "Reopened editor source differs for \(title)")
    }

    @MainActor
    private func sourceEditor(_ app: XCUIApplication) throws -> XCUIElement {
        let editor = app.textViews["formula.source.input"].firstMatch
        if !editor.exists {
            let toggle = element("formula.source.toggle", app)
            try require(toggle.waitForExistence(timeout: 10), "The visible formula source toggle is missing")
            toggle.click()
        }
        try require(editor.waitForExistence(timeout: 10) && editor.isHittable, "The native source editor is not visible")
        return editor
    }

    @MainActor
    private func show2D(_ app: XCUIApplication) throws {
        let picker = element("workspace.presentation", app)
        try require(picker.waitForExistence(timeout: 15), "Reopened document has no workspace view selector")
        let button = picker.buttons["二维"].firstMatch
        let radio = picker.radioButtons["二维"].firstMatch
        if button.exists { button.click() }
        else if radio.exists { radio.click() }
        else { throw WorkflowFailure(message: "The actual segmented picker exposes no 2D button/radio control") }
    }

    @MainActor
    private func verifyIntersections(app: XCUIApplication) throws {
        let report = element("workspace.analysis.report", app)
        try require(report.waitForExistence(timeout: 45), "Automatic inspector analysis did not produce a report")
        let points = app.descendants(matching: .any).matching(identifier: "function.point.intersection")
        let count = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: points)
        try require(XCTWaiter.wait(for: [count], timeout: 30) == .completed, "The inspector did not list exactly two intersections")
        let expected = Set(["交点，横坐标 -2，纵坐标 0，已证明", "交点，横坐标 4，纵坐标 6，已证明"])
        try require(Set(intersectionLabels(app)) == expected, "Displayed intersections/proof labels differ from the independent reference")
        let inspector = element("workspace.inspector", app)
        try require(inspector.exists, "The actual inspector container is missing")
        for label in expected.sorted() {
            let point = points.matching(NSPredicate(format: "label == %@", label)).firstMatch
            for _ in 0..<24 {
                if point.isHittable { break }
                inspector.scroll(byDeltaX: 0, deltaY: -260)
            }
            try require(point.isHittable, "An intersection exists in accessibility data but cannot be brought into view: \(label)")
        }
    }

    @MainActor
    private func intersectionLabels(_ app: XCUIApplication) -> [String] {
        app.descendants(matching: .any).matching(identifier: "function.point.intersection").allElementsBoundByIndex.map(\.label).sorted()
    }

    @MainActor
    private func save(_ document: URL, app: XCUIApplication, output: URL) throws {
        app.typeKey("s", modifierFlags: .command)
        let save = app.windows.buttons["Save"].firstMatch
        try require(save.waitForExistence(timeout: 15), "The real NSSavePanel did not appear")
        let name = app.windows.textFields.matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", "NSSavePanelFileNameField", "Save As")).firstMatch
        try require(name.waitForExistence(timeout: 10), "NSSavePanel filename field could not be located")
        replace(name, with: document.lastPathComponent)
        try goTo(document.deletingLastPathComponent(), app: app)
        try capture("03-system-save-panel", app: app, output: output)
        try require(save.exists && save.isEnabled && save.isHittable, "Native Save button is unavailable")
        save.click()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: document.path) }, object: nil)
        try require(XCTWaiter.wait(for: [saved], timeout: 20) == .completed, "The native document writer did not create the file")
        try wait(save, predicate: "exists == false", message: "Save panel remained open")
    }

    @MainActor
    private func open(_ document: URL, app: XCUIApplication, output: URL) throws {
        app.typeKey("o", modifierFlags: .command)
        let open = app.windows["open-panel"].buttons["OKButton"].firstMatch
        try require(open.waitForExistence(timeout: 15), "The real NSOpenPanel did not appear")
        try goTo(document, app: app)
        try capture("04-system-open-panel", app: app, output: output)
        try require(open.exists && open.isEnabled && open.isHittable, "The UI-saved file is not selectable in NSOpenPanel")
        open.click()
        try wait(open, predicate: "exists == false", message: "Open panel remained open")
        try require(element("workspace.insert", app).waitForExistence(timeout: 20), "The native document reader did not open the saved workspace")
    }

    @MainActor
    private func goTo(_ url: URL, app: XCUIApplication) throws {
        app.typeKey("g", modifierFlags: [.command, .shift])
        let go = app.windows.buttons["Go"].firstMatch
        try require(go.waitForExistence(timeout: 10), "The system Go to Folder sheet did not appear")
        // This is normal keyboard input into the sheet's initial focused field.
        app.typeKey("a", modifierFlags: .command)
        app.typeText(url.path)
        try require(go.isHittable && go.isEnabled, "The system path confirmation is unavailable")
        go.click()
        try wait(go, predicate: "exists == false", message: "The system path field did not accept the requested location")
    }

    @MainActor
    private func inspectCanvas(_ name: String, app: XCUIApplication, output: URL) throws -> [String: Any] {
        let canvas = element("workspace.plot2d.canvas", app)
        try require(canvas.waitForExistence(timeout: 30), "The actual 2D Canvas is absent")
        try wait(canvas, predicate: "label == %@", argument: "二维数学图像，2 个图形分量", message: "The plot renderer did not produce both curves")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false", message: "The plot renderer did not finish")
        let samplingDisclaimer = "Finite adaptive samples cannot prove continuity or resolve all narrow features."
        let diagnostics = app.staticTexts.matching(identifier: "workspace.plot2d.diagnostic").allElementsBoundByIndex.map(\.label).sorted()
        try require(diagnostics == ["学生抛物线：" + samplingDisclaimer, "学生直线：" + samplingDisclaimer].sorted(),
                    "The renderer's actual diagnostics differ from the two fixed sampling limitations")
        try require(!element("workspace.plot2d.interaction-error", app).exists, "The plot interaction reported an error")
        try require(canvas.frame.width >= 180 && canvas.frame.height >= 350,
                    "The visible Canvas is too small to inspect both curves above its retained diagnostic overlay")
        let screenshot = canvas.screenshot()
        let bytes = screenshot.pngRepresentation
        try bytes.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        guard let bitmap = NSBitmapImageRep(data: bytes) else { throw WorkflowFailure(message: "Canvas screenshot is not a decodable bitmap") }
        try require(bitmap.pixelsWide >= 180 && bitmap.pixelsHigh >= 180, "Canvas screenshot is too small for the specified geometry checks")
        let scale = Double(bitmap.pixelsWide) / Double(max(1, canvas.frame.width))
        let radius = max(2, Int(ceil(4 * scale)))
        var probes: [[String: Any]] = []
        // Independent screen-space assertions, never supplied to the app.
        // The default new-document viewport is [-10,10] on each axis. The
        // read-only helper verifier independently checks that saved viewport.
        let parabola = [-3.5, -3.0, -1.5, -0.5, 0.5, 1.5, 2.5, 3.5].map { ($0, ($0 * $0 - 4) / 2) }
        let line = [-4.0, -3.0, 0.5, 2.0, 4.5, 6.0, 7.0].map { ($0, $0 + 2) }
        let empty = [(-8.0, 8.0), (-6.0, 6.0), (7.0, 3.0), (6.0, 0.0)]
        for (kind, locations) in [("parabola", parabola), ("line", line), ("background-control", empty)] {
            for (x, y) in locations {
                let px = Int(((x + 10) / 20 * Double(bitmap.pixelsWide)).rounded())
                let py = Int(((10 - y) / 20 * Double(bitmap.pixelsHigh)).rounded())
                let expectBlue = kind == "parabola", expectOrange = kind == "line"
                var blue = false, orange = false
                for ix in max(0, px - radius)...min(bitmap.pixelsWide - 1, px + radius) {
                    for iy in max(0, py - radius)...min(bitmap.pixelsHigh - 1, py + radius) {
                        guard let color = bitmap.colorAt(x: ix, y: iy)?.usingColorSpace(.sRGB) else { continue }
                        if color.blueComponent - color.redComponent > 0.2,
                           color.blueComponent - color.greenComponent > 0.1 { blue = true }
                        if color.redComponent - color.greenComponent > 0.2,
                           color.greenComponent - color.blueComponent > 0.1 { orange = true }
                    }
                }
                probes.append(["curve": kind, "x": x, "y": y, "pixelX": px, "pixelY": py,
                               "radiusPixels": radius, "expectedBlueStroke": expectBlue, "observedBlueStroke": blue,
                               "expectedOrangeStroke": expectOrange, "observedOrangeStroke": orange])
                try require(blue == expectBlue && orange == expectOrange, "Canvas pixel probe failed for \(kind) at (\(x), \(y)); inspect retained PNG")
            }
        }
        return ["png": name + ".png", "pngSHA256": digest(bytes), "pixelWidth": bitmap.pixelsWide,
                "pixelHeight": bitmap.pixelsHigh, "probes": probes, "viewport": [-10, 10, -10, 10], "diagnostics": diagnostics,
                "reference": "independent equations y=(x*x-4)/2 and y=x+2; default #0A84FF parabola and #FF9500 line"]
    }

    @MainActor
    private func capture(_ name: String, app: XCUIApplication, output: URL) throws {
        let screenshot = app.screenshot()
        try screenshot.pngRepresentation.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        let tree = app.debugDescription
        try tree.write(to: output.appendingPathComponent(name + "-accessibility.txt"), atomically: true, encoding: .utf8)
        let accessibility = XCTAttachment(string: tree)
        accessibility.name = name + "-accessibility"; accessibility.lifetime = .keepAlways; add(accessibility)
    }

    @MainActor
    private func element(_ identifier: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func replace(_ field: XCUIElement, with value: String) {
        field.click(); field.typeKey("a", modifierFlags: .command); field.typeText(value)
    }

    @MainActor
    private func wait(_ object: Any, predicate: String, argument: String? = nil, message: String) throws {
        let predicate = argument.map { NSPredicate(format: predicate, $0) } ?? NSPredicate(format: predicate)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: object)
        try require(XCTWaiter.wait(for: [expectation], timeout: 30) == .completed, message)
    }

    private func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw WorkflowFailure(message: message) }
    }

    private func directory(_ value: String?, name: String) throws -> URL {
        guard let value, value.hasPrefix("/") else { throw WorkflowFailure(message: "Run script/test_native_student_ui.py: missing absolute \(name)") }
        let url = URL(fileURLWithPath: value, isDirectory: true).standardizedFileURL
        var isDirectory: ObjCBool = false
        try require(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue,
                    "Missing directory: \(url.path)")
        return url
    }


    /// Attach only files produced by this test. The surrounding Python runner
    /// exports these original bytes using xcresulttool; it never makes a
    /// replacement workspace or changes the UI receipt's original file path.
    @MainActor
    private static func attachEvidence(from output: URL) throws {
        let manager = FileManager.default
        let stems: Set<String> = [
            "00-empty-workspace", "01-entered-curves-and-intersections",
            "02-canvas-before-save", "03-system-save-panel", "04-system-open-panel",
            "05-reopened-curves-and-intersections", "06-canvas-after-reopen",
            "99-final-ui-state", "failure"
        ]
        var names: Set<String> = ["UIResults.json"]
        for stem in stems {
            names.insert(stem + ".png")
            names.insert(stem + "-accessibility.txt")
        }
        var files: [[String: Any]] = []
        var totalBytes = 0
        for relative in (Array(names) + ["Documents/StudentWorkflow.axiom"]).sorted() {
            let url = output.appendingPathComponent(relative)
            guard manager.fileExists(atPath: url.path) else { continue }
            let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
                throw WorkflowFailure(message: "UI evidence is not an original regular file: \(relative)")
            }
            let bytes = try Data(contentsOf: url)
            totalBytes += bytes.count
            guard bytes.count <= 32 * 1024 * 1024, totalBytes <= 64 * 1024 * 1024 else {
                throw WorkflowFailure(message: "UI evidence exceeds its attachment budget")
            }
            files.append(["path": relative, "bytes": bytes.count,
                          "sha256": SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
                          "base64": bytes.base64EncodedString()])
        }
        let archive: [String: Any] = [
            "schemaVersion": 1, "kind": "axiom-native-ui-evidence",
            "testIdentifier": "StudentWorkflowUITests/testTypedCurvesIntersectionsSaveAndReopen()",
            "evidenceDirectory": output.path, "files": files
        ]
        let bytes = try JSONSerialization.data(withJSONObject: archive, options: [.sortedKeys])
        XCTContext.runActivity(named: "Retain original UI files through XCTest") { activity in
            let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
            attachment.name = "AxiomStudentUIEvidence"
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
    }

    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    private func write(_ receipt: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }
}
