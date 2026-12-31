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
        var files: [String: Data] = [:]
        var inspectorLayouts: [[String: Any]] = []
        let format: String
        let attachmentName: String

        init(format: String = "io.github.airanluo-dot.Axiom.student-evidence", attachmentName: String = "AxiomStudentEvidence") {
            self.format = format; self.attachmentName = attachmentName
        }

        // The runner can attach evidence to its own Xcode result. It does
        // not need write permission for the checkout or artifact folder.
        func export() throws {
            let contents = files.keys.sorted().compactMap { name -> [String: String]? in
                guard let data = files[name] else { return nil }
                return ["name": name, "base64": data.base64EncodedString(),
                        "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()]
            }
            let envelope: [String: Any] = ["format": format,
                                            "version": 1, "files": contents]
            let bytes = try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys])
            XCTContext.runActivity(named: "Export student UI evidence") { activity in
                let payload = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
                payload.name = attachmentName
                payload.lifetime = .keepAlways
                activity.add(payload)
            }
        }
    }

    @MainActor
    func testTypedCurvesIntersectionsSaveAndReopen() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let outputURL = try directory(environment["AXIOM_UI_OUTPUT_PATH"], name: "AXIOM_UI_OUTPUT_PATH")
        let appURL = try directory(environment["AXIOM_UI_APP_PATH"], name: "AXIOM_UI_APP_PATH")
        let document = outputURL.appendingPathComponent("Documents/StudentWorkflow.axiom")
        try require(!FileManager.default.fileExists(atPath: document.path), "Refusing to replace an existing test document")
        try require(FileManager.default.fileExists(atPath: document.deletingLastPathComponent().path), "The runner must prepare an empty Documents directory")
        let app = XCUIApplication(url: appURL)
        let output = EvidenceState()
        // Argument-domain preferences do not rewrite the user's defaults. The
        // product strings remain Chinese; system Open/Save buttons use English.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-appearance", "light", "-localAIEnabled", "NO"]
        // XCTest also runs teardown after framework-level interaction failures
        // that do not arrive as a Swift Error in the catch below.
        let retainFinalState: @Sendable () async throws -> Void = { @MainActor [app, output] in
            if app.state != .notRunning {
                if output.testDocumentIsOpen && app.windows.count > 0 {
                    let screenshot = app.screenshot()
                    output.files["99-final-ui-state.png"] = screenshot.pngRepresentation
                    output.files["99-final-ui-state-accessibility.txt"] = Data(app.debugDescription.utf8)
                    XCTContext.runActivity(named: "Retain final actual UI state") { activity in
                        let attachment = XCTAttachment(screenshot: screenshot)
                        attachment.name = "99-final-ui-state"; attachment.lifetime = .keepAlways
                        activity.add(attachment)
                    }
                }
                app.terminate()
            }
            try output.export()
        }
        addTeardownBlock(retainFinalState)
        var receipt: [String: Any] = [
            "schemaVersion": 2, "test": "testTypedCurvesIntersectionsSaveAndReopen",
            "appPath": appURL.path, "documentPath": document.path,
            "inputMethod": "visible native formula source editor; synthesized keyboard events",
            "expressions": ["y=(x²−4)/2", "y=x+2"],
            "nativeUIExecuted": false, "status": "running",
            "physicalMacAcceptance": "pending", "fullVisualReview": "pending"
        ]
        do {
            receipt["currentStep"] = "launch"
            try write(receipt, to: output)
            app.launch()
            try require(app.wait(for: .runningForeground, timeout: 30), "Packaged app did not become foreground")
            receipt["nativeUIExecuted"] = true
            receipt["currentStep"] = "new"
            try write(receipt, to: output)
            // NSOpenPanel also publishes a Touch Bar containing buttons with
            // the same titles. Query the actual window and control identifiers.
            let panel = app.windows["open-panel"].firstMatch
            let workspace = element("workspace.insert", app)
            if panel.waitForExistence(timeout: 4) {
                output.files["00-open-panel-accessibility.txt"] = Data(app.debugDescription.utf8)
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
            output.testDocumentIsOpen = true
            receipt["currentStep"] = "input"
            try write(receipt, to: output)
            try capture("00-empty-workspace", app: app, output: output)
            try addPlot(title: "学生抛物线", source: "y=(x²−4)/2", app: app)
            try addPlot(title: "学生直线", source: "y=x+2", app: app)
            try selectBlock("学生抛物线", source: "y=(x²−4)/2", app: app)
            try verifyIntersections(app: app)
            try capture("01-entered-curves-and-intersections", app: app, output: output)
            let before = try inspectCanvas("02-canvas-before-save", app: app, output: output)
            receipt["beforeSaveCanvas"] = before
            receipt["intersectionLabelsBeforeSave"] = intersectionLabels(app)
            receipt["currentStep"] = "save"
            try write(receipt, to: output)
            try save(document, app: app, output: output)
            let savedBytes = try Data(contentsOf: document)
            receipt["savedDocumentSHA256"] = digest(savedBytes)
            app.typeKey("w", modifierFlags: .command)
            try wait(element("workspace.plot2d.canvas", app), predicate: "exists == false", message: "Close did not dismiss the saved document")
            receipt["currentStep"] = "reopen"
            try write(receipt, to: output)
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
            receipt["studentFlowStatus"] = "passed"
            receipt["currentStep"] = "independent-window-undo-redo"
            try write(receipt, to: output)
            receipt["independentWindow"] = try verifyIndependentWindow(
                original: document, savedBytes: savedBytes, app: app, output: output)
            receipt["currentStep"] = "point-drag-trace-undo"
            try write(receipt, to: output)
            receipt["pointInteraction"] = try verifyPointInteraction(
                original: document, savedBytes: savedBytes, app: app, output: output)
            receipt["currentStep"] = "complete"
            receipt["status"] = "passed"
            receipt["completedSteps"] = ["new", "type-two-formulas", "draw-two-curves", "show-exact-intersections",
                                          "system-save-panel", "close", "system-open-panel", "read-both-editors",
                                          "recheck-intersections-and-canvas", "preserve-file-bytes",
                                          "independent-window", "insert-undo-redo", "save-second-document",
                                          "preserve-original-window-and-file"]
            try write(receipt, to: output)
            app.typeKey("w", modifierFlags: .command)
            try wait(element("workspace.insert", app), predicate: "exists == false",
                     message: "The final point document did not close before relaunch")
            output.testDocumentIsOpen = false
        } catch {
            receipt["status"] = "failed"
            receipt["applicationStateAtFailure"] = String(describing: app.state)
            receipt["error"] = String(describing: error)
            if output.testDocumentIsOpen && app.state != .notRunning { try? capture("failure", app: app, output: output) }
            try? write(receipt, to: output)
            throw error
        }
    }


    /// A second, independent native UI case. Its input, diagnostics, saved file
    /// and helper readback are separate from the original student workflow.
    @MainActor
    func testTypedStatisticalPlotsSaveAndReopen() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let outputURL = try directory(environment["AXIOM_UI_OUTPUT_PATH"], name: "AXIOM_UI_OUTPUT_PATH")
        let appURL = try directory(environment["AXIOM_UI_APP_PATH"], name: "AXIOM_UI_APP_PATH")
        let document = outputURL.appendingPathComponent("Documents/StatisticalWorkflow.axiom")
        try require(!FileManager.default.fileExists(atPath: document.path), "Refusing to replace a statistical test document")
        try require(FileManager.default.fileExists(atPath: document.deletingLastPathComponent().path),
                    "The runner must prepare the Documents directory")
        let app = XCUIApplication(url: appURL)
        let output = EvidenceState(format: "io.github.airanluo-dot.Axiom.statistical-evidence",
                                   attachmentName: "AxiomStatisticalEvidence")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-appearance", "light", "-localAIEnabled", "NO", "-showBilingualTerms", "YES"]
        let retainFinalState: @Sendable () async throws -> Void = { @MainActor [app, output] in
            if app.state != .notRunning {
                if output.testDocumentIsOpen && app.windows.count > 0 {
                    output.files["stat99-final-ui-state.png"] = app.screenshot().pngRepresentation
                    output.files["stat99-final-ui-state-accessibility.txt"] = Data(app.debugDescription.utf8)
                }
                app.terminate()
            }
            try output.export()
        }
        addTeardownBlock(retainFinalState)
        let references: [(title: String, source: String, summary: [String: String])] = [
            ("统计直方图", "histogram([-7,-7,-7,-6,-6,-5],1/2)", ["kind": "直方图 / Histogram", "count": "6", "binCount": "5", "binWidth": "0.5", "scale": "频数"]),
            ("统计点图", "dotplot([0,0,1,1,1,2],1/2)", ["kind": "点图 / Dot plot", "count": "6", "binWidth": "0.5", "position": "原始观测值"]),
            ("统计箱线图", "boxplot([7/2,4,4,4,5,5,5,6,6,13/2,19/2])", ["kind": "箱线图 / Box plot", "count": "11", "q1": "4", "median": "5", "q3": "6", "lowerWhisker": "3.5", "upperWhisker": "6.5", "outlierCount": "1"])
        ]
        var receipt: [String: Any] = [
            "schemaVersion": 1, "test": "testTypedStatisticalPlotsSaveAndReopen",
            "appPath": appURL.path, "documentPath": document.path,
            "inputMethod": "visible native formula source editor; synthesized keyboard events",
            "inputs": references.map { ["title": $0.title, "source": $0.source] },
            "nativeUIExecuted": false, "status": "running",
            "physicalMacAcceptance": "pending", "fullVisualReview": "pending",
            "finderSelectionVerification": "not-run"
        ]
        do {
            receipt["currentStep"] = "launch"
            try writeStatistical(receipt, to: output)
            app.launch()
            try require(app.wait(for: .runningForeground, timeout: 30), "Packaged app did not become foreground")
            receipt["nativeUIExecuted"] = true
            receipt["currentStep"] = "new"
            try writeStatistical(receipt, to: output)
            let panel = app.windows["open-panel"].firstMatch
            let workspace = element("workspace.insert", app)
            if panel.waitForExistence(timeout: 4) {
                output.files["stat00-open-panel-accessibility.txt"] = Data(app.debugDescription.utf8)
                let newDocument = panel.buttons["NewDocumentButton"].firstMatch
                try require(newDocument.waitForExistence(timeout: 10) && newDocument.isHittable,
                            "The opening NSOpenPanel has no visible New Document control")
                newDocument.click()
                try wait(panel, predicate: "exists == false", message: "New Document did not dismiss the Open panel")
                receipt["newDocumentCommand"] = "NSOpenPanel.NewDocumentButton"
            } else if workspace.exists {
                let empty = app.windows.buttons["新建表达式"].firstMatch
                if empty.waitForExistence(timeout: 10) {
                    receipt["newDocumentCommand"] = "empty-application-window"
                } else {
                    // Do not edit, close or capture an unknown restored document.
                    // A prior fixture must match its real saved block identity.
                    let rows = app.descendants(matching: .any).matching(
                        NSPredicate(format: "identifier BEGINSWITH %@", "workspace.block.row."))
                    receipt["launchWindowCount"] = app.windows.count
                    receipt["launchBlockCount"] = rows.count
                    try writeStatistical(receipt, to: output)
                    let pointURL = document.deletingLastPathComponent().appendingPathComponent("DraggedPoint.axiom")
                    guard app.windows.count == 1, rows.count == 1,
                          let data = try? Data(contentsOf: pointURL),
                          let point = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let blocks = point["blocks"] as? [[String: Any]], blocks.count == 1,
                          let id = blocks.first?["id"] as? String, UUID(uuidString: id) != nil,
                          rows.firstMatch.identifier == "workspace.block.row." + id else {
                        throw WorkflowFailure(message: "The statistical test requires a new, empty workspace")
                    }
                    app.typeKey("w", modifierFlags: .command)
                    try wait(workspace, predicate: "exists == false", message: "Restored point fixture stayed open")
                    try require(try Data(contentsOf: pointURL) == data, "Closing the restored fixture changed its bytes")
                    app.typeKey("n", modifierFlags: .command)
                    receipt["newDocumentCommand"] = "command-n-after-restored-point"
                }
            } else {
                app.typeKey("n", modifierFlags: .command)
                receipt["newDocumentCommand"] = "command-n"
            }
            try require(workspace.waitForExistence(timeout: 20)
                        && app.windows.buttons["新建表达式"].firstMatch.waitForExistence(timeout: 10),
                        "The native New command did not produce an empty statistical workspace")
            output.testDocumentIsOpen = true
            try capture("stat00-empty-workspace", app: app, output: output)
            var beforeSummaries: [[String: Any]] = []
            for (index, reference) in references.enumerated() {
                receipt["currentStep"] = "input-\(index + 1)"
                try writeStatistical(receipt, to: output)
                try addPlot(title: reference.title, source: reference.source, app: app)
                beforeSummaries.append(try inspectStatisticalSummary(reference.summary, app: app, output: output))
                receipt["inspectorBeforeSave"] = beforeSummaries
                try capture("stat01-input-\(index + 1)", app: app, output: output)
                try writeStatistical(receipt, to: output)
            }
            receipt["currentStep"] = "canvas-before-save"
            try writeStatistical(receipt, to: output)
            let before = try inspectStatisticalCanvas("stat02-canvas-before-save", app: app, output: output)
            receipt["beforeSaveCanvas"] = before
            try writeStatistical(receipt, to: output)
            try require(before["passed"] as? Bool == true, "Statistical Canvas probes failed before save; inspect retained PNG and coordinates")
            receipt["currentStep"] = "save"
            try writeStatistical(receipt, to: output)
            try save(document, app: app, output: output, evidencePrefix: "stat03")
            let saved = try Data(contentsOf: document)
            receipt["savedDocumentSHA256"] = digest(saved)
            receipt["savedDocumentBytes"] = saved.count
            try writeStatistical(receipt, to: output)
            app.typeKey("w", modifierFlags: .command)
            try wait(element("workspace.plot2d.canvas", app), predicate: "exists == false",
                     message: "Close did not dismiss the saved statistical workspace")
            output.testDocumentIsOpen = false
            receipt["currentStep"] = "reopen"
            try writeStatistical(receipt, to: output)
            try open(document, app: app, output: output, evidencePrefix: "stat04")
            output.testDocumentIsOpen = true
            try show2D(app)
            var afterSummaries: [[String: Any]] = []
            for (index, reference) in references.enumerated() {
                receipt["currentStep"] = "reopened-summary-\(index + 1)"
                try writeStatistical(receipt, to: output)
                try selectBlock(reference.title, source: reference.source, app: app)
                afterSummaries.append(try inspectStatisticalSummary(reference.summary, app: app, output: output))
                receipt["inspectorAfterReopen"] = afterSummaries
                try capture("stat05-reopened-\(index + 1)", app: app, output: output)
                try writeStatistical(receipt, to: output)
            }
            receipt["currentStep"] = "canvas-after-reopen"
            try writeStatistical(receipt, to: output)
            let after = try inspectStatisticalCanvas("stat06-canvas-after-reopen", app: app, output: output)
            receipt["afterReopenCanvas"] = after
            let reopened = try Data(contentsOf: document)
            receipt["reopenedDocumentSHA256"] = digest(reopened)
            receipt["reopenedDocumentBytes"] = reopened.count
            try writeStatistical(receipt, to: output)
            try require(after["passed"] as? Bool == true, "Statistical Canvas probes failed after reopen; inspect retained PNG and coordinates")
            try require(reopened == saved, "Native reopening or selection changed the saved statistical workspace bytes")
            receipt["defaultWorkflowStatus"] = "passed"
            receipt["currentStep"] = "statistical-settings"
            try writeStatistical(receipt, to: output)
            receipt["configurationWorkflow"] = try verifyStatisticalSettings(
                original: document, originalBytes: saved,
                configured: outputURL.appendingPathComponent("Documents/ConfiguredStatisticalWorkflow.axiom"),
                appPath: appURL.path, app: app, output: output)
            receipt["currentStep"] = "complete"
            receipt["completedSteps"] = ["new", "type-three-statistical-expressions", "inspect-three-summaries",
                "probe-three-native-graphs", "system-save-panel", "close", "system-open-panel",
                "read-three-editors-and-summaries", "reprobe-three-native-graphs", "preserve-file-bytes"]
            receipt["status"] = "passed"
            try writeStatistical(receipt, to: output)
            app.typeKey("w", modifierFlags: .command)
            try wait(element("workspace.plot2d.canvas", app), predicate: "exists == false",
                     message: "The final statistical window did not close")
            output.testDocumentIsOpen = false
        } catch {
            receipt["status"] = "failed"
            receipt["error"] = error.localizedDescription
            try? writeStatistical(receipt, to: output)
            if app.state != .notRunning && output.testDocumentIsOpen {
                try? capture("stat-failure", app: app, output: output)
            }
            throw error
        }
    }

    @MainActor
    private func inspectStatisticalSummary(_ expected: [String: String], app: XCUIApplication, output: EvidenceState) throws -> [String: Any] {
        let summaries = app.descendants(matching: .any).matching(identifier: "workspace.analysis.statistical")
        let single = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: summaries)
        try require(XCTWaiter.wait(for: [single], timeout: 45) == .completed,
                    "The selected graph did not produce exactly one statistical summary")
        let inspector = element("workspace.inspector", app)
        try require(inspector.exists, "The visible statistical inspector is missing")
        // XCTest screen coordinates start at the top of the primary display;
        // AppKit's screen rectangles start at its bottom. Record the actual
        // display geometry before testing visibility, without moving a window
        // or changing the display used by the product.
        let displays = NSScreen.screens
        let primary = try XCTUnwrap(displays.first)
        let visibleFrames = displays.map { screen in
            let visible = screen.visibleFrame
            return CGRect(x: visible.minX, y: primary.frame.maxY - visible.maxY,
                          width: visible.width, height: visible.height)
        }
        let frame = inspector.frame
        func coordinates(_ rect: CGRect) -> [Double] {
            [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
        }
        let withinVisibleDisplay = visibleFrames.contains { $0.contains(frame) }
        output.inspectorLayouts.append([
            "schemaVersion": 1, "inspectorFrame": coordinates(frame),
            "visibleDisplayFrames": visibleFrames.map(coordinates),
            "windowFrames": app.windows.allElementsBoundByIndex.map { coordinates($0.frame) },
            "withinVisibleDisplay": withinVisibleDisplay,
            "testMovedOrResizedWindow": false, "testChangedDisplay": false
        ])
        try require(withinVisibleDisplay,
                    "The statistical inspector extends outside the visible display: \(frame)")
        let titles = ["kind": "类型", "count": "观测值", "binCount": "分组数", "binWidth": "组距",
                      "scale": "纵轴", "position": "横坐标", "q1": "第一四分位数", "median": "中位数",
                      "q3": "第三四分位数", "lowerWhisker": "下须", "upperWhisker": "上须", "outlierCount": "离群值"]
        var fields: [String: Any] = [:]
        for key in expected.keys.sorted() {
            let identifier = "workspace.analysis.statistical." + key
            let value = app.staticTexts.matching(identifier: identifier).firstMatch
            try require(value.waitForExistence(timeout: 15), "Missing actual statistical summary value: \(identifier)")
            for _ in 0..<24 {
                if value.isHittable { break }
                inspector.scroll(byDeltaX: 0, deltaY: value.frame.midY < inspector.frame.midY ? 260 : -260)
            }
            try require(value.isHittable, "Statistical value cannot be brought into view: \(identifier)")
            let title = try XCTUnwrap(titles[key])
            let result = try XCTUnwrap(expected[key])
            try wait(value, predicate: "label == %@", argument: title,
                     message: "The statistical field lost its name at \(key)")
            try wait(value, predicate: "value == %@", argument: result,
                     message: "The visible statistical summary differs at \(key)")
            let displayed = try XCTUnwrap(value.value as? String)
            try require(value.label == title && displayed == result && value.isEnabled && value.isHittable,
                        "Cannot read the named statistical field: \(key)")
            fields[key] = ["identifier": value.identifier, "label": value.label,
                           "value": displayed, "hittable": value.isHittable, "enabled": value.isEnabled]
        }
        return ["status": "passed", "fields": fields]
    }

    @MainActor
    private func inspectStatisticalCanvas(_ name: String, app: XCUIApplication, output: EvidenceState) throws -> [String: Any] {
        let canvas = element("workspace.plot2d.canvas", app)
        try require(canvas.waitForExistence(timeout: 30), "The actual statistical Canvas is absent")
        try wait(canvas, predicate: "label == %@", argument: "二维数学图像，3 个图形分量",
                 message: "The Canvas did not retain all three statistical components")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false", message: "Statistical rendering did not finish")
        let diagnostics = app.staticTexts.matching(identifier: "workspace.plot2d.diagnostic").allElementsBoundByIndex.map(\.label)
        try require(diagnostics.isEmpty && !element("workspace.plot2d.interaction-error", app).exists,
                    "The statistical renderer reported a diagnostic instead of the complete marks")
        try require(canvas.frame.width >= 320 && canvas.frame.height >= 300,
                    "The actual Canvas is too small for the fixed bin and stack probes")
        let shot = canvas.screenshot()
        let bytes = shot.pngRepresentation
        output.files[name + ".png"] = bytes
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        guard let bitmap = NSBitmapImageRep(data: bytes) else { throw WorkflowFailure(message: "Statistical Canvas PNG cannot be decoded") }
        let scale = Double(bitmap.pixelsWide) / Double(canvas.frame.width)
        try require(scale.isFinite && scale > 0 && bitmap.pixelsWide >= 320 && bitmap.pixelsHigh >= 300,
                    "The statistical Canvas has no valid pixel scale")
        let radius = max(1, Int(ceil(1.5 * scale)))
        let colors: [(name: String, red: Double, green: Double, blue: Double)] = [
            ("blue", 10.0 / 255, 132.0 / 255, 1),
            ("orange", 1, 149.0 / 255, 0),
            ("purple", 175.0 / 255, 82.0 / 255, 222.0 / 255)
        ]
        // These are independent world-coordinate expectations, never input to
        // the product. Empty-bin, extra-dot, flipped and extra-whisker controls
        // accompany the positive marks. The real document retains the viewport.
        let references: [(id: String, x: Double, y: Double, expected: String)] = [
            ("histogram-interior-1", -7.00, 0.50, "blue"),
            ("histogram-interior-2", -7.00, 1.50, "blue"),
            ("histogram-interior-3", -7.00, 2.50, "blue"),
            ("histogram-interior-4", -6.00, 0.50, "blue"),
            ("histogram-interior-5", -6.00, 1.50, "blue"),
            ("histogram-interior-6", -5.00, 0.50, "blue"),
            ("histogram-height-control-1", -7.00, 3.50, "none"),
            ("histogram-height-control-2", -6.00, 2.50, "none"),
            ("histogram-height-control-3", -5.00, 1.50, "none"),
            ("histogram-gap-control-1", -7.50, 1.00, "none"),
            ("histogram-gap-control-2", -6.50, 1.00, "none"),
            ("histogram-gap-control-3", -5.50, 0.50, "none"),
            ("histogram-gap-control-4", -4.50, 0.50, "none"),
            ("histogram-gap-control-5", -7.00, -0.50, "none"),
            ("dot-stack-1", 0.00, 1.00, "orange"),
            ("dot-stack-2", 0.00, 2.00, "orange"),
            ("dot-stack-3", 1.00, 1.00, "orange"),
            ("dot-stack-4", 1.00, 2.00, "orange"),
            ("dot-stack-5", 1.00, 3.00, "orange"),
            ("dot-stack-6", 2.00, 1.00, "orange"),
            ("dot-gap-control-1", 0.00, 3.00, "none"),
            ("dot-gap-control-2", 1.00, 4.00, "none"),
            ("dot-gap-control-3", 2.00, 2.00, "none"),
            ("dot-gap-control-4", 0.50, 1.00, "none"),
            ("dot-gap-control-5", 1.00, 1.50, "none"),
            ("dot-gap-control-6", 1.00, -1.00, "none"),
            ("box-mark-1", 4.50, 1.00, "purple"),
            ("box-mark-2", 5.50, 1.00, "purple"),
            ("box-mark-3", 4.00, 0.50, "purple"),
            ("box-mark-4", 6.00, 1.50, "purple"),
            ("box-mark-5", 3.75, 1.00, "purple"),
            ("box-mark-6", 6.25, 1.00, "purple"),
            ("box-mark-7", 3.50, 0.80, "purple"),
            ("box-mark-8", 6.50, 1.20, "purple"),
            ("box-mark-9", 9.50, 1.00, "purple"),
            ("box-gap-control-1", 3.00, 1.00, "none"),
            ("box-gap-control-2", 7.50, 1.00, "none"),
            ("box-gap-control-3", 9.50, 2.00, "none"),
            ("box-gap-control-4", 5.00, 2.00, "none"),
            ("box-gap-control-5", 5.00, 0.00, "none"),
            ("box-gap-control-6", 9.00, 1.00, "none")
        ]
        var probes: [[String: Any]] = []
        var passed = true
        for probe in references {
            let px = Int(((probe.x + 10) / 20 * Double(bitmap.pixelsWide)).rounded())
            let py = Int(((10 - probe.y) / 20 * Double(bitmap.pixelsHigh)).rounded())
            var observed: Set<String> = []
            for ix in max(0, px - radius)...min(bitmap.pixelsWide - 1, px + radius) {
                for iy in max(0, py - radius)...min(bitmap.pixelsHigh - 1, py + radius) {
                    guard let color = bitmap.colorAt(x: ix, y: iy)?.usingColorSpace(.sRGB),
                          color.alphaComponent >= 0.95 else { continue }
                    for target in colors where abs(Double(color.redComponent) - target.red) <= 0.12
                        && abs(Double(color.greenComponent) - target.green) <= 0.12
                        && abs(Double(color.blueComponent) - target.blue) <= 0.12 {
                        observed.insert(target.name)
                    }
                }
            }
            let actual = observed.sorted()
            let matches = actual == (probe.expected == "none" ? [] : [probe.expected])
            passed = passed && matches
            probes.append(["id": probe.id, "x": probe.x, "y": probe.y, "pixelX": px, "pixelY": py,
                           "radiusPixels": radius, "expectedColor": probe.expected,
                           "observedColors": actual, "passed": matches])
        }
        func frame(_ value: CGRect) -> [Double] {
            [Double(value.minX), Double(value.minY), Double(value.width), Double(value.height)]
        }
        return ["passed": passed, "png": name + ".png", "pngSHA256": digest(bytes),
                "pixelWidth": bitmap.pixelsWide, "pixelHeight": bitmap.pixelsHigh,
                "canvasFrame": frame(canvas.frame), "windowFrame": frame(app.windows.firstMatch.frame),
                "viewport": [-10, 10, -10, 10], "diagnostics": diagnostics, "probes": probes,
                "pixelColorRule": "sRGB component distance <= 0.12, alpha >= 0.95; radius ceil(1.5 * scale)",
                "reference": "Docs/ValidationCases/NativeStatisticalWorkflow.json; 41 fixed world-coordinate probes"]
    }

    @MainActor
    private func writeStatistical(_ receipt: [String: Any], to output: EvidenceState) throws {
        var snapshot = receipt
        snapshot["inspectorLayouts"] = output.inspectorLayouts
        output.files["StatisticalUIResults.json"] = try JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted, .sortedKeys])
    }


    @MainActor
    private func verifyStatisticalSettings(original: URL, originalBytes: Data, configured: URL,
                                           appPath: String, app: XCUIApplication,
                                           output: EvidenceState) throws -> [String: Any] {
        try require(!FileManager.default.fileExists(atPath: configured.path), "Refusing to replace a configured statistical document")
        try require(try Data(contentsOf: original) == originalBytes, "The default statistical document changed before settings")
        let configuredOptions: [[String: Any]] = [
            ["alignment": "left", "scale": "density", "position": "exact", "excludeOutliers": true, "verticalOffset": 1, "boxHeight": 1],
            ["alignment": "left", "scale": "count", "position": "binned", "excludeOutliers": true, "verticalOffset": 1, "boxHeight": 1],
            ["alignment": "center", "scale": "count", "position": "exact", "excludeOutliers": false, "verticalOffset": -3, "boxHeight": 2]
        ]
        let undoneOptions: [[String: Any]] = [
            ["alignment": "left", "scale": "density", "position": "exact", "excludeOutliers": true, "verticalOffset": 1, "boxHeight": 1],
            ["alignment": "left", "scale": "count", "position": "binned", "excludeOutliers": true, "verticalOffset": 1, "boxHeight": 1],
            ["alignment": "center", "scale": "count", "position": "exact", "excludeOutliers": false, "verticalOffset": 1, "boxHeight": 1]
        ]
        let references: [(title: String, source: String)] = [
            ("统计直方图", "histogram([-7,-7,-7,-6,-6,-5],1/2)"),
            ("统计点图", "dotplot([0,0,1,1,1,2],1/2)"),
            ("统计箱线图", "boxplot([7/2,4,4,4,5,5,5,6,6,13/2,19/2])")
        ]
        let expectedSummaries: [[String: String]] = [
            ["kind": "直方图 / Histogram", "count": "6", "binCount": "5", "binWidth": "0.5", "scale": "概率密度"],
            ["kind": "点图 / Dot plot", "count": "6", "binWidth": "0.5", "position": "分组中心"],
            ["kind": "箱线图 / Box plot", "count": "11", "q1": "4", "median": "5", "q3": "6", "lowerWhisker": "3.5", "upperWhisker": "9.5", "outlierCount": "1"]
        ]
        let expectedControls: [[String: String]] = [
            ["alignment": "左边界对齐", "scale": "概率密度"],
            ["alignment": "左边界对齐", "position": "分组中心"],
            ["outliers": "0", "offset": "-3", "height": "2"]
        ]
        var actions: [[String: Any]] = []
        var snapshots: [[String: Any]] = []
        var receipt: [String: Any] = [
            "schemaVersion": 1, "kind": "axiom-native-statistical-settings",
            "test": "testTypedStatisticalPlotsSaveAndReopen", "nativeUIExecuted": true,
            "appPath": appPath, "originalDocumentPath": original.path,
            "configuredDocumentPath": configured.path, "originalDocumentSHA256": digest(originalBytes),
            "status": "running", "currentStep": "save-as", "physicalMacAcceptance": "pending",
            "finderSelectionVerification": "not-run"
        ]
        func retain() throws {
            receipt["actions"] = actions; receipt["snapshots"] = snapshots
            receipt["inspectorLayouts"] = output.inspectorLayouts
            output.files["StatisticalSettingsUIResults.json"] = try JSONSerialization.data(
                withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
        }
        do {
            try retain()
            receipt["saveAsCommand"] = try saveStatisticalCopy(configured, app: app, output: output)
            let initial = try statisticalFileObservation(configured, stage: "save-as-default")
            try require(initial.bytes == originalBytes, "System Save As changed the original mathematical workspace bytes")
            try require(try Data(contentsOf: original) == originalBytes, "System Save As changed the original file")
            snapshots.append(initial.record)
            try retain()

            receipt["currentStep"] = "histogram-controls"
            try retain()
            try selectBlock(references[0].title, source: references[0].source, app: app)
            actions.append(try chooseStatisticalPicker("alignment", before: "中心对齐", after: "左边界对齐", block: 0, app: app))
            try retain()
            actions.append(try chooseStatisticalPicker("scale", before: "频数", after: "概率密度", block: 0, app: app))
            try retain()
            var controls = [try inspectStatisticalControls(expectedControls[0], app: app)]
            var summaries = [try inspectStatisticalSummary(expectedSummaries[0], app: app, output: output)]
            try capture("settings08-histogram", app: app, output: output)

            receipt["currentStep"] = "dot-controls"
            try retain()
            try selectBlock(references[1].title, source: references[1].source, app: app)
            actions.append(try chooseStatisticalPicker("alignment", before: "中心对齐", after: "左边界对齐", block: 1, app: app))
            try retain()
            actions.append(try chooseStatisticalPicker("position", before: "原始观测值", after: "分组中心", block: 1, app: app))
            try retain()
            controls.append(try inspectStatisticalControls(expectedControls[1], app: app))
            summaries.append(try inspectStatisticalSummary(expectedSummaries[1], app: app, output: output))
            try capture("settings09-dotplot", app: app, output: output)

            receipt["currentStep"] = "box-controls"
            try retain()
            try selectBlock(references[2].title, source: references[2].source, app: app)
            let toggle = try visibleStatisticalControl("outliers", app: app)
            let beforeToggle = try statisticalControlText(toggle)
            try require(beforeToggle == "1", "The default outlier Toggle is not on")
            let toggleTime = ProcessInfo.processInfo.systemUptime
            toggle.click()
            try wait(toggle, predicate: "value == 0 OR value == '0'", message: "The visible outlier Toggle did not turn off")
            let afterToggle = try statisticalControlText(toggle)
            try require(afterToggle == "0", "The native outlier Toggle has an unexpected value")
            actions.append(["block": 2, "kind": "toggle", "id": toggle.identifier,
                            "before": beforeToggle == "1", "after": afterToggle == "1",
                            "beforeRaw": beforeToggle, "afterRaw": afterToggle,
                            "issuedUptime": toggleTime, "observedUptime": ProcessInfo.processInfo.systemUptime])
            try retain()
            actions.append(try typeStatisticalDimension("offset", before: 1, after: "-3", app: app))
            try retain()
            actions.append(try typeStatisticalDimension("height", before: 1, after: "2", app: app))
            try retain()
            try capture("settings10-box-drafts", app: app, output: output)
            let apply = try visibleStatisticalControl("apply", app: app)
            let applyLabel = apply.label, applyTime = ProcessInfo.processInfo.systemUptime
            try require(apply.isEnabled, "The actual Apply button is disabled")
            apply.click()
            actions.append(["block": 2, "kind": "apply", "id": apply.identifier, "label": applyLabel,
                            "issuedUptime": applyTime, "observedUptime": ProcessInfo.processInfo.systemUptime])
            try retain()
            controls.append(try inspectStatisticalControls(expectedControls[2], app: app))
            summaries.append(try inspectStatisticalSummary(expectedSummaries[2], app: app, output: output))
            receipt["controlsApplied"] = controls
            receipt["summariesApplied"] = summaries
            receipt["currentStep"] = "applied"
            try retain()
            try capture("settings11-applied", app: app, output: output)
            let appliedCanvas = try inspectConfiguredStatisticalCanvas("settings11-canvas-applied", undone: false, app: app, output: output)
            receipt["appliedCanvas"] = appliedCanvas
            try retain()
            try require(appliedCanvas["passed"] as? Bool == true, "The configured native Canvas differs from the fixed reference")
            let applied = try saveStatisticalState(configured, expected: configuredOptions,
                                                  initial: initial.object, stage: "applied", app: app)
            snapshots.append(applied.record)
            try require(try Data(contentsOf: original) == originalBytes, "Configuring the copy changed the default statistical file")
            try retain()

            // Give the actual plot focus so Cmd-Z reaches the document Undo
            // manager rather than an NSTextField's local editing undo stack.
            try focusStatisticalCanvas(app)
            receipt["currentStep"] = "undo"
            receipt["undoCommand"] = ["keys": "command-z", "issuedUptime": ProcessInfo.processInfo.systemUptime]
            try retain()
            app.typeKey("z", modifierFlags: .command)
            receipt["undoControls"] = try inspectStatisticalControls(["outliers": "0", "offset": "1", "height": "1"], app: app)
            try capture("settings12-undo", app: app, output: output)
            let undoCanvas = try inspectConfiguredStatisticalCanvas("settings12-canvas-undo", undone: true, app: app, output: output)
            receipt["undoCanvas"] = undoCanvas
            try retain()
            try require(undoCanvas["passed"] as? Bool == true, "Native Undo did not restore the original box dimensions")
            let undone = try saveStatisticalState(configured, expected: undoneOptions,
                                                 initial: initial.object, stage: "undo", app: app)
            snapshots.append(undone.record)
            try require(try Data(contentsOf: original) == originalBytes, "Undo in the copy changed the default statistical file")
            try retain()

            try focusStatisticalCanvas(app)
            receipt["currentStep"] = "redo"
            receipt["redoCommand"] = ["keys": "command-shift-z", "issuedUptime": ProcessInfo.processInfo.systemUptime]
            try retain()
            app.typeKey("z", modifierFlags: [.command, .shift])
            receipt["redoControls"] = try inspectStatisticalControls(expectedControls[2], app: app)
            try capture("settings13-redo", app: app, output: output)
            let redoCanvas = try inspectConfiguredStatisticalCanvas("settings13-canvas-redo", undone: false, app: app, output: output)
            receipt["redoCanvas"] = redoCanvas
            try retain()
            try require(redoCanvas["passed"] as? Bool == true, "Native Redo did not restore the configured statistical marks")
            let redone = try saveStatisticalState(configured, expected: configuredOptions,
                                                 initial: initial.object, stage: "redo", app: app)
            snapshots.append(redone.record)
            receipt["configuredSavedSHA256"] = digest(redone.bytes)
            try retain()

            receipt["currentStep"] = "reopen"
            try retain()
            app.typeKey("w", modifierFlags: .command)
            try wait(element("workspace.plot2d.canvas", app), predicate: "exists == false",
                     message: "The configured statistical window did not close")
            output.testDocumentIsOpen = false
            try open(configured, app: app, output: output, evidencePrefix: "settings14")
            output.testDocumentIsOpen = true
            try show2D(app)
            var reopenedControls: [[String: Any]] = [], reopenedSummaries: [[String: Any]] = []
            for (index, reference) in references.enumerated() {
                receipt["currentStep"] = "reopened-control-\(index + 1)"
                try retain()
                try selectBlock(reference.title, source: reference.source, app: app)
                reopenedControls.append(try inspectStatisticalControls(expectedControls[index], app: app))
                reopenedSummaries.append(try inspectStatisticalSummary(expectedSummaries[index], app: app, output: output))
                try capture("settings15-reopened-\(index + 1)", app: app, output: output)
            }
            receipt["controlsAfterReopen"] = reopenedControls
            receipt["summariesAfterReopen"] = reopenedSummaries
            let reopenedCanvas = try inspectConfiguredStatisticalCanvas("settings15-canvas-reopened", undone: false, app: app, output: output)
            receipt["reopenedCanvas"] = reopenedCanvas
            try retain()
            try require(reopenedCanvas["passed"] as? Bool == true, "Reopening changed the configured native statistical graph")
            let reopened = try statisticalFileObservation(configured, stage: "reopened")
            try validateStatisticalSettingsState(reopened.object, initial: initial.object, expected: configuredOptions)
            try require(reopened.bytes == redone.bytes, "Opening the configured document changed its saved bytes")
            snapshots.append(reopened.record)
            receipt["configuredReopenedSHA256"] = digest(reopened.bytes)
            try require(try Data(contentsOf: original) == originalBytes, "The complete settings workflow changed the default file")
            receipt["originalDocumentSHA256After"] = digest(try Data(contentsOf: original))
            receipt["currentStep"] = "complete"; receipt["status"] = "passed"
            try retain()
            guard let packet = output.files["StatisticalSettingsUIResults.json"] else {
                throw WorkflowFailure(message: "Missing settings evidence packet")
            }
            return ["status": "passed", "evidence": "StatisticalSettingsUIResults.json", "evidenceSHA256": digest(packet),
                    "configuredDocumentPath": configured.path, "configuredDocumentSHA256": digest(reopened.bytes),
                    "originalDocumentSHA256": digest(originalBytes)]
        } catch {
            receipt["status"] = "failed"; receipt["error"] = String(describing: error)
            receipt["applicationStateAtFailure"] = String(describing: app.state)
            try? retain()
            if app.state != .notRunning && output.testDocumentIsOpen {
                try? capture("settings-failure", app: app, output: output)
            }
            throw error
        }
    }

    @MainActor
    private func saveStatisticalCopy(_ destination: URL, app: XCUIApplication, output: EvidenceState) throws -> String {
        let file = app.menuBars.menuBarItems["File"].firstMatch
        try require(file.exists && file.isHittable, "The actual native File menu is unavailable")
        file.click()
        let command = app.menuItems.matching(identifier: "saveDocumentAs:").firstMatch
        try require(command.waitForExistence(timeout: 10) && command.isEnabled, "The actual Save As command is unavailable")
        try capture("settings07-save-as-menu", app: app, output: output)
        let invocation: String
        if command.isHittable {
            command.click()
            invocation = "File.saveDocumentAs:"
        } else {
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey("s", modifierFlags: [.command, .shift, .option])
            invocation = "command-shift-option-s"
        }
        let panel = app.sheets["save-panel"].firstMatch
        try require(panel.waitForExistence(timeout: 15), "Save As did not open the real NSSavePanel")
        let name = panel.textFields["saveAsNameTextField"].firstMatch
        let save = panel.buttons["OKButton"].firstMatch
        try require(name.waitForExistence(timeout: 10) && name.isHittable, "The Save As filename field is missing")
        replace(name, with: destination.lastPathComponent)
        try wait(name, predicate: "value == %@", argument: destination.lastPathComponent, message: "Save As changed the requested filename")
        try goTo(destination.deletingLastPathComponent(), app: app, output: output, step: "settings07-location")
        try require(name.value as? String == destination.lastPathComponent, "Save As directory selection changed the filename")
        try capture("settings07-system-save-panel", app: app, output: output)
        try require(save.exists && save.isEnabled && save.isHittable, "The actual Save As confirmation is unavailable")
        save.click()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: destination.path)
        }, object: nil)
        try require(XCTWaiter.wait(for: [saved], timeout: 20) == .completed, "Save As did not create the configured file")
        try wait(save, predicate: "exists == false", message: "The Save As panel remained open")
        return invocation
    }

    @MainActor
    private func visibleStatisticalControl(_ key: String, app: XCUIApplication) throws -> XCUIElement {
        let id = "workspace.statistics." + key
        let control = element(id, app)
        try require(control.waitForExistence(timeout: 20), "The actual statistical control is missing: \(id)")
        let inspector = element("workspace.inspector", app)
        for _ in 0..<24 {
            if control.isHittable { break }
            inspector.scroll(byDeltaX: 0, deltaY: control.frame.midY < inspector.frame.midY ? 260 : -260)
        }
        try require(control.isHittable && control.isEnabled && control.identifier == id,
                    "The statistical control cannot be operated visibly: \(id)")
        return control
    }

    @MainActor
    private func statisticalControlText(_ control: XCUIElement) throws -> String {
        if let value = control.value as? String { return value }
        if let value = control.value as? NSNumber { return value.stringValue }
        throw WorkflowFailure(message: "A native statistical control has no readable value: " + control.identifier)
    }

    @MainActor
    private func chooseStatisticalPicker(_ key: String, before: String, after: String, block: Int,
                                         app: XCUIApplication) throws -> [String: Any] {
        let control = try visibleStatisticalControl(key, app: app)
        let previous = try statisticalControlText(control)
        try require(previous == before, "The statistical Picker starts with an unexpected selection")
        let issued = ProcessInfo.processInfo.systemUptime
        control.click()
        let choice = app.menuItems[after].firstMatch
        try require(choice.waitForExistence(timeout: 10) && choice.isHittable && choice.isEnabled,
                    "The actual statistical Picker has no visible choice: " + after)
        choice.click()
        try wait(control, predicate: "value == %@", argument: after, message: "The native statistical Picker did not retain its selection")
        let selected = try statisticalControlText(control)
        try require(selected == after, "The statistical Picker selected a different value")
        return ["block": block, "kind": "picker", "id": control.identifier,
                "before": previous, "after": selected,
                "issuedUptime": issued, "observedUptime": ProcessInfo.processInfo.systemUptime]
    }

    @MainActor
    private func typeStatisticalDimension(_ key: String, before: Double, after: String,
                                          app: XCUIApplication) throws -> [String: Any] {
        let field = try visibleStatisticalControl(key, app: app)
        let previous = try statisticalControlText(field)
        guard let old = Double(previous), old.isFinite, old == before else {
            throw WorkflowFailure(message: "The statistical numeric field starts with an unexpected value: " + key)
        }
        let issued = ProcessInfo.processInfo.systemUptime
        replace(field, with: after)
        try wait(field, predicate: "value == %@", argument: after, message: "The visible statistical dimension did not retain the typed value")
        let entered = try statisticalControlText(field)
        guard let number = Double(entered), number.isFinite else { throw WorkflowFailure(message: "The typed statistical dimension is not finite") }
        return ["block": 2, "kind": "text", "id": field.identifier,
                "before": old, "after": number, "beforeRaw": previous, "afterRaw": entered,
                "issuedUptime": issued, "observedUptime": ProcessInfo.processInfo.systemUptime]
    }

    @MainActor
    private func inspectStatisticalControls(_ expected: [String: String], app: XCUIApplication) throws -> [String: Any] {
        var fields: [String: Any] = [:]
        for key in expected.keys.sorted() {
            let control = try visibleStatisticalControl(key, app: app)
            let raw = try statisticalControlText(control)
            if key == "offset" || key == "height" {
                guard let expectedText = expected[key], let expectedNumber = Double(expectedText),
                      let observed = Double(raw), observed.isFinite, observed == expectedNumber else {
                    throw WorkflowFailure(message: "The actual statistical numeric control differs at " + key)
                }
            } else {
                try require(raw == expected[key], "The actual statistical selection differs at " + key)
            }
            fields[key] = ["identifier": control.identifier, "label": control.label,
                           "value": raw, "hittable": control.isHittable]
        }
        return ["status": "passed", "fields": fields]
    }

    @MainActor
    private func focusStatisticalCanvas(_ app: XCUIApplication) throws {
        let canvas = element("workspace.plot2d.canvas", app)
        try require(canvas.exists && canvas.isHittable, "The real Canvas cannot receive document Undo/Redo focus")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.96)).click()
    }

    @MainActor
    private func statisticalFileObservation(_ document: URL, stage: String) throws
        -> (bytes: Data, object: [String: Any], record: [String: Any]) {
        let before = try FileManager.default.attributesOfItem(atPath: document.path)
        let bytes = try Data(contentsOf: document)
        let after = try FileManager.default.attributesOfItem(atPath: document.path)
        guard let size = after[.size] as? NSNumber, let previousSize = before[.size] as? NSNumber,
              let modified = after[.modificationDate] as? Date, let previousModified = before[.modificationDate] as? Date,
              after[.type] as? FileAttributeType == .typeRegular,
              size.intValue == bytes.count, size == previousSize, modified == previousModified,
              !bytes.isEmpty, bytes.count <= 1_048_576,
              let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let blocks = object["blocks"] as? [[String: Any]], blocks.count == 3,
              let id = object["id"] as? String, let revision = object["revision"] as? String else {
            throw WorkflowFailure(message: "The actual configured document is absent, changing or malformed: " + stage)
        }
        let record: [String: Any] = [
            "stage": stage, "path": document.path, "base64": bytes.base64EncodedString(),
            "sha256": digest(bytes), "byteCount": bytes.count,
            "observedUnixTime": Date().timeIntervalSince1970, "observedUptime": ProcessInfo.processInfo.systemUptime,
            "fileModificationUnixTime": modified.timeIntervalSince1970, "documentID": id, "revision": revision,
            "configurations": blocks.map { $0["statisticalPlot"] ?? NSNull() }
        ]
        return (bytes, object, record)
    }

    @MainActor
    private func saveStatisticalState(_ document: URL, expected: [[String: Any]],
                                      initial: [String: Any], stage: String, app: XCUIApplication) throws
        -> (bytes: Data, object: [String: Any], record: [String: Any]) {
        let expectedBytes = try JSONSerialization.data(withJSONObject: expected, options: [.sortedKeys])
        let issued = ProcessInfo.processInfo.systemUptime
        app.typeKey("s", modifierFlags: .command)
        // Only read the actual file. No snapshot, document writer or helper
        // operation is invoked by this test.
        let predicate = NSPredicate { _, _ in
            guard let raw = try? Data(contentsOf: document), raw.count <= 1_048_576,
                  let value = try? JSONSerialization.jsonObject(with: raw),
                  let object = value as? [String: Any],
                  let blocks = object["blocks"] as? [[String: Any]], blocks.count == 3 else { return false }
            let configurations = blocks.map { $0["statisticalPlot"] ?? NSNull() }
            guard let actual = try? JSONSerialization.data(withJSONObject: configurations, options: [.sortedKeys]) else { return false }
            return actual == expectedBytes
        }
        let saved = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        try require(XCTWaiter.wait(for: [saved], timeout: 30) == .completed,
                    "The native writer did not save the actual statistical state: " + stage)
        var observed = try statisticalFileObservation(document, stage: stage)
        try validateStatisticalSettingsState(observed.object, initial: initial, expected: expected)
        observed.record["saveCommand"] = "command-s"
        observed.record["saveIssuedUptime"] = issued
        return observed
    }

    private func validateStatisticalSettingsState(_ actual: [String: Any], initial: [String: Any],
                                                  expected: [[String: Any]]) throws {
        guard var blocks = actual["blocks"] as? [[String: Any]], blocks.count == 3,
              var originals = initial["blocks"] as? [[String: Any]], originals.count == 3 else {
            throw WorkflowFailure(message: "The statistical settings changed the block count")
        }
        for index in blocks.indices {
            guard let values = blocks[index]["statisticalPlot"] as? [String: Any] else {
                throw WorkflowFailure(message: "A configured statistical block lost its options")
            }
            try require(NSDictionary(dictionary: values).isEqual(to: expected[index]), "A saved statistical option differs")
            blocks[index].removeValue(forKey: "statisticalPlot")
            originals[index].removeValue(forKey: "statisticalPlot")
        }
        var normalized = actual, original = initial
        normalized.removeValue(forKey: "revision"); original.removeValue(forKey: "revision")
        normalized["blocks"] = blocks; original["blocks"] = originals
        try require(NSDictionary(dictionary: normalized).isEqual(to: original),
                    "Statistical settings changed source, identity, style, viewport or an unrelated document field")
    }

    @MainActor
    private func inspectConfiguredStatisticalCanvas(_ name: String, undone: Bool,
                                                    app: XCUIApplication, output: EvidenceState) throws -> [String: Any] {
        let canvas = element("workspace.plot2d.canvas", app)
        try require(canvas.waitForExistence(timeout: 30), "The configured statistical Canvas is absent")
        try wait(canvas, predicate: "label == %@", argument: "二维数学图像，3 个图形分量",
                 message: "The configured renderer lost a statistical component")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false",
                 message: "The configured statistical renderer did not finish")
        let diagnostics = app.staticTexts.matching(identifier: "workspace.plot2d.diagnostic").allElementsBoundByIndex.map(\.label)
        try require(diagnostics.isEmpty && !element("workspace.plot2d.interaction-error", app).exists,
                    "The configured statistical graph reported a rendering error")
        try require(canvas.frame.width >= 480 && canvas.frame.height >= 300,
                    "The Canvas is too small to resolve the quarter-unit binned dot displacement")
        let shot = canvas.screenshot()
        let bytes = shot.pngRepresentation
        output.files[name + ".png"] = bytes
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        guard let bitmap = NSBitmapImageRep(data: bytes) else { throw WorkflowFailure(message: "Configured Canvas PNG cannot be decoded") }
        let scale = Double(bitmap.pixelsWide) / Double(canvas.frame.width)
        try require(scale.isFinite && scale > 0 && bitmap.pixelsWide >= 480 && bitmap.pixelsHigh >= 300,
                    "Configured Canvas has invalid pixel dimensions")
        let radius = max(1, Int(ceil(1.5 * scale)))
        let colors: [(String, Double, Double, Double)] = [
            ("blue", 10.0 / 255, 132.0 / 255, 1),
            ("orange", 1, 149.0 / 255, 0),
            ("purple", 175.0 / 255, 82.0 / 255, 222.0 / 255)
        ]
        let references: [(id: String, x: Double, configuredY: Double, undoY: Double, color: String)] = [
            ("configured-histogram-interior-1", -6.75, 0.25, 0.25, "blue"),
            ("configured-histogram-interior-2", -6.75, 0.75, 0.75, "blue"),
            ("configured-histogram-interior-3", -5.75, 0.16666666666666666, 0.16666666666666666, "blue"),
            ("configured-histogram-interior-4", -5.75, 0.5, 0.5, "blue"),
            ("configured-histogram-interior-5", -4.75, 0.16666666666666666, 0.16666666666666666, "blue"),
            ("configured-histogram-interior-6", -7.0, 0.5, 0.5, "blue"),
            ("configured-histogram-height-control-1", -6.75, 1.5, 1.5, "none"),
            ("configured-histogram-height-control-2", -5.75, 1.1666666666666667, 1.1666666666666667, "none"),
            ("configured-histogram-height-control-3", -4.75, 0.8333333333333334, 0.8333333333333334, "none"),
            ("configured-histogram-gap-control-1", -7.25, 0.5, 0.5, "none"),
            ("configured-histogram-gap-control-2", -6.25, 0.5, 0.5, "none"),
            ("configured-histogram-gap-control-3", -5.25, 0.25, 0.25, "none"),
            ("configured-histogram-gap-control-4", -4.25, 0.25, 0.25, "none"),
            ("configured-histogram-gap-control-5", -6.75, -0.5, -0.5, "none"),
            ("configured-dot-stack-1", 0.25, 1.0, 1.0, "orange"),
            ("configured-dot-stack-2", 0.25, 2.0, 2.0, "orange"),
            ("configured-dot-stack-3", 1.25, 1.0, 1.0, "orange"),
            ("configured-dot-stack-4", 1.25, 2.0, 2.0, "orange"),
            ("configured-dot-stack-5", 1.25, 3.0, 3.0, "orange"),
            ("configured-dot-stack-6", 2.25, 1.0, 1.0, "orange"),
            ("configured-dot-shift-control-1", 0.0, 1.0, 1.0, "none"),
            ("configured-dot-shift-control-2", 1.0, 1.0, 1.0, "none"),
            ("configured-dot-shift-control-3", 2.0, 1.0, 1.0, "none"),
            ("configured-dot-shift-control-4", 0.25, 3.0, 3.0, "none"),
            ("configured-dot-shift-control-5", 1.25, 4.0, 4.0, "none"),
            ("configured-dot-shift-control-6", 2.25, 2.0, 2.0, "none"),
            ("configured-box-mark-1", 4.5, -3.0, 1.0, "purple"),
            ("configured-box-mark-2", 5.5, -3.0, 1.0, "purple"),
            ("configured-box-mark-3", 4.0, -4.0, 0.5, "purple"),
            ("configured-box-mark-4", 6.0, -2.0, 1.5, "purple"),
            ("configured-box-mark-5", 3.75, -3.0, 1.0, "purple"),
            ("configured-box-mark-6", 7.5, -3.0, 1.0, "purple"),
            ("configured-box-mark-7", 3.5, -3.4, 0.8, "purple"),
            ("configured-box-mark-8", 9.5, -2.6, 1.2, "purple"),
            ("configured-box-mark-9", 9.5, -3.0, 1.0, "purple"),
            ("configured-box-gap-control-1", 3.0, -3.0, 1.0, "none"),
            ("configured-box-gap-control-2", 5.0, 1.0, 3.0, "none"),
            ("configured-box-gap-control-3", 9.5, 1.0, 3.0, "none"),
            ("configured-box-gap-control-4", 5.0, -1.0, 2.0, "none"),
            ("configured-box-gap-control-5", 5.0, -5.0, 0.0, "none"),
            ("configured-box-gap-control-6", 7.5, -2.0, 1.5, "none")
        ]
        var probes: [[String: Any]] = []
        var passed = true
        for probe in references {
            let y = undone ? probe.undoY : probe.configuredY
            let px = Int(((probe.x + 10) / 20 * Double(bitmap.pixelsWide)).rounded())
            let py = Int(((10 - y) / 20 * Double(bitmap.pixelsHigh)).rounded())
            var seen: Set<String> = []
            for ix in max(0, px - radius)...min(bitmap.pixelsWide - 1, px + radius) {
                for iy in max(0, py - radius)...min(bitmap.pixelsHigh - 1, py + radius) {
                    guard let color = bitmap.colorAt(x: ix, y: iy)?.usingColorSpace(.sRGB),
                          color.alphaComponent >= 0.95 else { continue }
                    for target in colors where abs(Double(color.redComponent) - target.1) <= 0.12
                        && abs(Double(color.greenComponent) - target.2) <= 0.12
                        && abs(Double(color.blueComponent) - target.3) <= 0.12 { seen.insert(target.0) }
                }
            }
            let actual = seen.sorted()
            let matched = actual == (probe.color == "none" ? [] : [probe.color])
            passed = passed && matched
            probes.append(["id": probe.id, "x": probe.x, "y": y, "pixelX": px, "pixelY": py,
                           "radiusPixels": radius, "expectedColor": probe.color,
                           "observedColors": actual, "passed": matched])
        }
        func frame(_ value: CGRect) -> [Double] {
            [Double(value.minX), Double(value.minY), Double(value.width), Double(value.height)]
        }
        return ["passed": passed, "state": undone ? "undo" : "configured",
                "png": name + ".png", "pngSHA256": digest(bytes),
                "pixelWidth": bitmap.pixelsWide, "pixelHeight": bitmap.pixelsHigh,
                "canvasFrame": frame(canvas.frame), "windowFrame": frame(app.windows.firstMatch.frame),
                "viewport": [-10, 10, -10, 10], "diagnostics": diagnostics, "probes": probes,
                "reference": "Docs/ValidationCases/NativeStatisticalSettingsWorkflow.json; 41 independent world-coordinate probes"]
    }


    @MainActor
    private func copyVisiblePointCoordinates(_ readout: XCUIElement, app: XCUIApplication,
                                             output: EvidenceState) throws -> [String: Any] {
        try require(readout.isHittable && readout.isEnabled && readout.identifier == "workspace.analysis.point",
                    "The actual point coordinate field cannot be selected")
        let value = readout.value as? String
        try require(value == "(1, 2)", "The visible original coordinate text changed before copying")
        let frame = readout.frame
        try require(frame.width > 20 && frame.height > 8, "The actual coordinate text has no selectable frame")
        // Select with real mouse input inside the NSTextField. No Cmd-A is
        // sent without a proven field-editor focus, and no pasteboard value
        // is cleared or written by the test.
        readout.click()
        let start = readout.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 1, dy: frame.height / 2))
        let end = readout.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.width - 1, dy: frame.height / 2))
        start.click(forDuration: 0.25, thenDragTo: end)
        try capture("09-point-coordinate-selection", app: app, output: output)
        guard let selectionPNG = output.files["09-point-coordinate-selection.png"],
              let selectionAX = output.files["09-point-coordinate-selection-accessibility.txt"] else {
            throw WorkflowFailure(message: "The actual coordinate selection capture is missing")
        }
        let before = NSPasteboard.general.changeCount
        let issued = ProcessInfo.processInfo.systemUptime
        app.typeKey("c", modifierFlags: .command)
        let deadline = Date().addingTimeInterval(5)
        while NSPasteboard.general.changeCount <= before && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        let after = NSPasteboard.general.changeCount
        let copied = after > before ? NSPasteboard.general.string(forType: .string) : nil
        let bytes = copied.map { Data($0.utf8) }
        let passed = after > before && copied == value && copied == "(1, 2)"
        var record: [String: Any] = [
            "schemaVersion": 1, "kind": "axiom-native-point-coordinate-copy",
            "test": "testTypedCurvesIntersectionsSaveAndReopen", "nativeUIExecuted": true,
            "status": passed ? "passed" : "failed",
            "fieldIdentifier": readout.identifier, "fieldLabel": readout.label,
            "fieldValue": value ?? "", "fieldFrame": [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)],
            "selectionMethod": "mouse-drag-across-visible-textfield",
            "selectionStartOffset": [1.0, Double(frame.height / 2)],
            "selectionEndOffset": [Double(frame.width - 1), Double(frame.height / 2)],
            "copyCommand": "command-c", "pasteboardChangeCountBefore": before,
            "pasteboardChangeCountAfter": after, "copyIssuedUptime": issued,
            "observedUptime": ProcessInfo.processInfo.systemUptime,
            "testWrotePasteboard": false, "selectionCapture": "09-point-coordinate-selection",
            "selectionPNG_SHA256": digest(selectionPNG), "selectionAX_SHA256": digest(selectionAX)
        ]
        // Only the known synthetic coordinates can be included in an artifact.
        if passed, let copied, let bytes {
            record["copiedText"] = copied; record["copiedBytes"] = bytes.count
            record["copiedSHA256"] = digest(bytes)
        }
        let raw = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        output.files["PointCoordinateCopy.json"] = raw
        try require(passed, "Actual user coordinate selection and Cmd-C did not copy the complete visible point text")
        return ["status": "passed", "evidence": "PointCoordinateCopy.json", "evidenceSHA256": digest(raw)]
    }

    /// Each call to typeText is a single timed system event. Preserve actual
    /// keyboard input and check the live editor after each bounded sequence.
    @MainActor
    private func typeLongSource(_ value: String, into field: XCUIElement) {
        field.click()
        field.typeKey("a", modifierFlags: .command)
        var remainder = value[...]
        var prefix = ""
        while !remainder.isEmpty {
            let chunk = String(remainder.prefix(8))
            remainder = remainder.dropFirst(chunk.count)
            field.typeText(chunk)
            prefix += chunk
            let current = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", prefix), object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [current], timeout: 10), .completed,
                           "The visible source editor lost input at character \(prefix.count)")
        }
    }

    @MainActor
    private func toggleSamplingDetails(_ app: XCUIApplication, show: Bool) throws {
        let button = element("workspace.plot2d.sampling", app)
        try require(button.waitForExistence(timeout: 10) && button.isHittable &&
                    button.label == "有限采样不能证明曲线连续，也可能遗漏局部细节。",
                    "The common sampling limitation is not visible")
        let detail = app.staticTexts.matching(identifier: "workspace.plot2d.diagnostic").firstMatch
        try require(detail.exists != show, "Unexpected initial state for the two regular curves")
        button.click()
        try wait(detail, predicate: show ? "exists == true" : "exists == false",
                 message: "The sampling detail did not change its disclosure state")
    }

    /// Exercise two live document windows through their visible controls.
    /// Both files are produced by the native Save panel, never by a test encoder.
    @MainActor
    private func verifyIndependentWindow(original: URL, savedBytes: Data,
                                         app: XCUIApplication, output: EvidenceState) throws -> [String: Any] {
        let windows = app.windows.containing(.any, identifier: "workspace.insert")
        try wait(windows, predicate: "count == 1", message: "Expected one original document before opening the independent window")
        let originalTitle = windows.firstMatch.title
        try require(!originalTitle.isEmpty, "The original native document has no accessible window title")
        app.typeKey("n", modifierFlags: .command)
        try wait(windows, predicate: "count == 2", message: "New did not create a second live document window")
        let empty = app.windows.containing(.button, identifier: "新建表达式").firstMatch
        try require(empty.waitForExistence(timeout: 15), "The second document did not start empty")
        let independentTitle = empty.title
        try require(!independentTitle.isEmpty && independentTitle != originalTitle,
                    "The two native documents have indistinguishable window titles")
        let originalWindow = app.windows.matching(NSPredicate(format: "title == %@", originalTitle)).firstMatch
        let independent = app.windows.matching(NSPredicate(format: "title == %@", independentTitle)).firstMatch
        try require(originalWindow.exists, "Opening the second document replaced the first window")
        try capture("07-new-window", app: app, output: output)
        independent.buttons["新建表达式"].firstMatch.click()

        let toggle = independent.descendants(matching: .any).matching(identifier: "formula.source.toggle").firstMatch
        var editor = independent.textViews["formula.source.input"].firstMatch
        if !editor.exists {
            try require(toggle.waitForExistence(timeout: 10), "The independent document has no source editor toggle")
            toggle.click()
            editor = independent.textViews["formula.source.input"].firstMatch
        }
        try require(editor.waitForExistence(timeout: 10) && editor.isHittable,
                    "The independent native source editor is not visible")
        replace(editor, with: "2+3")
        try wait(editor, predicate: "value == %@", argument: "2+3",
                 message: "The independent source editor did not retain its expression")
        let result = independent.staticTexts["workspace.block.result"].firstMatch
        try wait(result, predicate: "label == '5' OR value == '5'",
                 message: "The independent document did not display its actual computed result")

        let rows = independent.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "workspace.block.row."))
        try wait(rows, predicate: "count == 1", message: "The independent document started with unexpected blocks")
        independent.descendants(matching: .any).matching(identifier: "workspace.insert").firstMatch.click()
        let expression = app.menuItems["表达式"].firstMatch
        try require(expression.waitForExistence(timeout: 10), "The Insert menu has no expression item")
        expression.click()
        try wait(rows, predicate: "count == 2", message: "Inserting a second expression did not update the independent sidebar")
        app.typeKey("z", modifierFlags: .command)
        try wait(rows, predicate: "count == 1", message: "Native Undo did not remove the inserted block")
        app.typeKey("z", modifierFlags: [.command, .shift])
        try wait(rows, predicate: "count == 2", message: "Native Redo did not restore the inserted block")
        try require(originalWindow.exists, "Undo or Redo closed the original document")
        let originalRows = originalWindow.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "workspace.block.row."))
        try require(originalRows.count == 2, "An independent insertion or undo changed the original document's sidebar")

        let second = original.deletingLastPathComponent().appendingPathComponent("IndependentWorkspace.axiom")
        try require(!FileManager.default.fileExists(atPath: second.path), "Refusing to overwrite an existing independent document")
        try capture("07-independent-window-after-redo", app: app, output: output)
        try save(second, app: app, output: output, evidencePrefix: "07")
        let secondBytes = try Data(contentsOf: second)
        let secondObject = try JSONSerialization.jsonObject(with: secondBytes) as? [String: Any]
        let originalObject = try JSONSerialization.jsonObject(with: savedBytes) as? [String: Any]
        let blocks = secondObject?["blocks"] as? [[String: Any]] ?? []
        try require(blocks.count == 2 && blocks[0]["source"] as? String == "2+3" &&
                    blocks[1]["source"] as? String == "",
                    "The system-saved independent document does not retain the typed and redone blocks")
        let originalIDs = Set((originalObject?["blocks"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        let independentIDs = Set(blocks.compactMap { $0["id"] as? String })
        try require(originalIDs.count == 2 && independentIDs.count == 2 &&
                    originalIDs.isDisjoint(with: independentIDs),
                    "Independent documents reused block identities")
        try require(secondObject?["id"] as? String != originalObject?["id"] as? String,
                    "The independent document reused the original document identity")
        app.typeKey("w", modifierFlags: .command)
        try wait(windows, predicate: "count == 1", message: "Closing the second document did not leave exactly one original window")
        try require(originalWindow.exists, "Closing the second document also closed the original")
        try selectBlock("学生直线", source: "y=x+2", app: app)
        try selectBlock("学生抛物线", source: "y=(x²−4)/2", app: app)
        try verifyIntersections(app: app)
        let canvas = try inspectCanvas("08-original-after-independent-window", app: app, output: output)
        app.typeKey("s", modifierFlags: .command)
        try require(try Data(contentsOf: original) == savedBytes,
                    "Working in another document changed the original file bytes")
        return ["status": "passed", "newWindowCommand": "command-n",
                "simultaneousDocumentWindows": 2, "computedSource": "2+3", "computedResult": "5",
                "originalTitle": originalTitle, "independentTitle": independentTitle,
                "originalIntersectionLabelsAfter": intersectionLabels(app),
                "sidebarCounts": [1, 2, 1, 2], "undoCommand": "command-z",
                "redoCommand": "command-shift-z", "documentPath": second.path,
                "documentSHA256": digest(secondBytes), "separateDocumentAndBlockIDs": true,
                "originalDocumentSHA256After": digest(try Data(contentsOf: original)),
                "originalCanvasAfter": canvas]
    }

    /// The third document starts empty. Only actual mouse and keyboard events
    /// change its point; the saved source is read back, never injected.
    @MainActor
    private func verifyPointInteraction(original: URL, savedBytes: Data,
                                        app: XCUIApplication, output: EvidenceState) throws -> [String: Any] {
        app.typeKey("w", modifierFlags: .command)
        try wait(element("workspace.insert", app), predicate: "exists == false",
                 message: "The first document did not close before the point workflow")
        app.typeKey("n", modifierFlags: .command)
        try require(app.windows.buttons["新建表达式"].firstMatch.waitForExistence(timeout: 15),
                    "The point workflow did not begin with an empty native document")
        try addPlot(title: "交互点", source: "(1,2)", app: app)
        let canvas = element("workspace.plot2d.canvas", app)
        try wait(canvas, predicate: "label == %@", argument: "二维数学图像，1 个图形分量",
                 message: "The point workflow did not produce exactly one graph component")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false",
                 message: "The initial point did not finish rendering")
        try require(app.state == .runningForeground, "The app left the foreground while inspecting the rendered point")
        let editor = try sourceEditor(app)
        let frame = canvas.frame
        try require(frame.width >= 180 && frame.height >= 180, "Point Canvas is too small for mouse-coordinate assertions")
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.4))
        let destination = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.3))
        start.hover()
        print("Hover AX label=\(canvas.label), value=\(String(describing: canvas.value)), frame=\(canvas.frame)")
        try wait(canvas, predicate: "value == %@", argument: "交互点，x 等于 1，y 等于 2",
                 message: "Pointer tracing did not report the actual original point")
        try require(canvas.isEnabled, "The accessible point readout is disabled")
        let pointReadout = element("workspace.analysis.point", app)
        try require(pointReadout.waitForExistence(timeout: 15),
                    "The workspace inspector did not expose the point coordinates")
        try wait(pointReadout, predicate: "label == %@", argument: "平面点，x 等于 1，y 等于 2",
                 message: "The actual point inspector lost its complete accessible coordinate label")
        try wait(pointReadout, predicate: "value == %@", argument: "(1, 2)",
                 message: "The actual point inspector lost its selectable coordinate value")
        let coordinateCopy = try copyVisiblePointCoordinates(pointReadout, app: app, output: output)
        try capture("09-point-before-drag", app: app, output: output)
        start.click(forDuration: 0.25, thenDragTo: destination)
        try wait(editor, predicate: "value != %@", argument: "(1,2)",
                 message: "Dragging the visible point did not edit its source")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false",
                 message: "Dragged point did not finish rendering")
        let draggedSource = try sourceValue(editor)
        try require(!draggedSource.contains("/"), "Dragged coordinates expanded into large fractions")
        let dragged = try keyboardPointTrace(app: app, canvas: canvas)
        // Event destinations are quantized to screen coordinates. This is a
        // one-screen-point input bound, not an engine accuracy tolerance.
        let tolerance = [20 / Double(frame.width) + 0.00002, 20 / Double(frame.height) + 0.00002]
        try require(abs(dragged[0] - 3) <= tolerance[0] && abs(dragged[1] - 4) <= tolerance[1],
                    "The mouse drag did not map to the independent default-viewport destination")
        try require(!element("workspace.plot2d.interaction-error", app).exists,
                    "Native point dragging reported an interaction error")
        try capture("10-point-after-drag", app: app, output: output)

        app.typeKey(.rightArrow, modifierFlags: .option)
        try wait(editor, predicate: "value != %@", argument: draggedSource,
                 message: "Option-Right did not move the focused point")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false",
                 message: "Keyboard-moved point did not finish rendering")
        let nudgedSource = try sourceValue(editor)
        try require(!nudgedSource.contains("/"), "Keyboard movement expanded the stored coordinates into fractions")
        let nudged = try keyboardPointTrace(app: app, canvas: canvas)
        try require(abs(nudged[0] - dragged[0] - 0.2) <= 0.00004 && abs(nudged[1] - dragged[1]) <= 0.00004,
                    "Keyboard movement did not apply one percent of the unchanged viewport")
        try capture("11-point-after-keyboard", app: app, output: output)

        app.typeKey("z", modifierFlags: .command)
        try wait(editor, predicate: "value == %@", argument: draggedSource,
                 message: "One native Undo did not restore the complete pre-nudge source")
        app.typeKey("z", modifierFlags: .command)
        try wait(editor, predicate: "value == %@", argument: "(1,2)",
                 message: "One more native Undo did not restore the entire drag as one document edit")
        let undone = try keyboardPointTrace(app: app, canvas: canvas)
        try require(undone == [1,2], "Coordinate tracing retained a stale point after Undo")
        app.typeKey("z", modifierFlags: [.command, .shift])
        try wait(editor, predicate: "value == %@", argument: draggedSource,
                 message: "Native Redo did not restore the complete drag")
        app.typeKey("z", modifierFlags: [.command, .shift])
        try wait(editor, predicate: "value == %@", argument: nudgedSource,
                 message: "Native Redo did not restore the keyboard movement")
        let redone = try keyboardPointTrace(app: app, canvas: canvas)
        try require(redone == nudged, "Coordinate tracing changed after native Redo")
        try capture("12-point-after-redo", app: app, output: output)

        let document = original.deletingLastPathComponent().appendingPathComponent("DraggedPoint.axiom")
        try require(!FileManager.default.fileExists(atPath: document.path), "Refusing to overwrite an existing point document")
        try save(document, app: app, output: output, evidencePrefix: "13")
        let bytes = try Data(contentsOf: document)
        let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
        let blocks = object?["blocks"] as? [[String: Any]] ?? []
        let settings = object?["settings"] as? [String: Any] ?? [:]
        try require(blocks.count == 1 && blocks[0]["source"] as? String == nudgedSource &&
                    blocks[0]["kind"] as? String == "plot2D" && blocks[0]["title"] as? String == "交互点",
                    "The system writer did not save the actual edited point")
        for (key, expected) in ["xMin": -10.0, "xMax": 10.0, "yMin": -10.0, "yMax": 10.0] {
            try require((settings[key] as? NSNumber)?.doubleValue == expected,
                        "Point dragging accidentally panned or changed the viewport")
        }
        // The document has now been saved once by NSSavePanel. Every subsequent
        // write below must come from the framework's autosave, while it remains
        // open. Neither the test nor either helper writes a workspace file.
        var autosave = try verifyAutosave(document, firstSavedBytes: bytes, source: nudgedSource,
                                          app: app, output: output)
        app.typeKey("w", modifierFlags: .command)
        try wait(canvas, predicate: "exists == false", message: "The point document did not close")
        try open(document, app: app, output: output, evidencePrefix: "14")
        try show2D(app)
        try selectBlock("交互点", source: nudgedSource, app: app)
        let reopened = try keyboardPointTrace(app: app, canvas: element("workspace.plot2d.canvas", app))
        try require(reopened == nudged, "Reopening the point document changed its traced coordinates")
        try capture("15-point-after-reopen", app: app, output: output)
        let reopenedObservation = try autosaveObservation(document, stage: "reopened")
        try require(reopenedObservation.bytes == autosave.bytes,
                    "Point readback or tracing rewrote its autosaved document")
        var observations = autosave.receipt["observations"] as? [[String: Any]] ?? []
        observations.append(reopenedObservation.record)
        autosave.receipt["observations"] = observations
        autosave.receipt["status"] = "passed"
        autosave.receipt["currentStep"] = "reopened-without-manual-save"
        try retainAutosave(autosave.receipt, output: output)
        guard let autosaveEvidence = output.files["AutosaveResults.json"] else {
            throw WorkflowFailure(message: "Missing actual autosave evidence attachment")
        }
        try require(try Data(contentsOf: original) == savedBytes, "Point interaction changed the original curve document")
        return ["status": "passed", "input": "(1,2)", "title": "交互点",
                "coordinateCopy": coordinateCopy,
                "mouseTarget": [3.0,4.0], "screenPointTolerance": tolerance,
                "canvasFrame": [Double(frame.minX),Double(frame.minY),Double(frame.width),Double(frame.height)],
                "viewport": [-10,10,-10,10], "afterMouseDrag": dragged, "afterKeyboardMove": nudged,
                "afterUndo": undone, "afterRedo": redone, "afterReopen": reopened,
                "sources": ["initial": "(1,2)", "dragged": draggedSource, "nudged": nudgedSource],
                "commands": ["mouse-hover", "mouse-drag", "right-arrow-trace", "option-right-arrow",
                             "command-z", "command-z", "command-shift-z", "command-shift-z",
                             "system-save-panel", "system-open-panel"],
                "documentPath": document.path, "documentSHA256": digest(autosave.bytes),
                "firstSavedDocumentSHA256": digest(bytes),
                "autosave": ["status": "passed", "evidence": "AutosaveResults.json",
                             "evidenceSHA256": digest(autosaveEvidence)],
                "reopenedDocumentSHA256": digest(try Data(contentsOf: document)),
                "originalDocumentSHA256After": digest(try Data(contentsOf: original)),
                "physicalTrackpadAcceptance": "pending"]
    }

    @MainActor
    private func autosaveObservation(_ document: URL, stage: String) throws
        -> (bytes: Data, object: [String: Any], record: [String: Any]) {
        let before = try FileManager.default.attributesOfItem(atPath: document.path)
        let bytes = try Data(contentsOf: document)
        let after = try FileManager.default.attributesOfItem(atPath: document.path)
        guard let size = after[.size] as? NSNumber,
              let modified = after[.modificationDate] as? Date,
              let previousModified = before[.modificationDate] as? Date,
              let previousSize = before[.size] as? NSNumber,
              after[.type] as? FileAttributeType == .typeRegular,
              size.intValue == bytes.count, size == previousSize, modified == previousModified,
              !bytes.isEmpty, bytes.count <= 1_048_576,
              let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let id = object["id"] as? String, let revision = object["revision"] as? String,
              let blocks = object["blocks"] as? [[String: Any]], blocks.count == 1,
              let blockID = blocks[0]["id"] as? String, let enabled = blocks[0]["enabled"] as? Bool,
              let source = blocks[0]["source"] as? String else {
            throw WorkflowFailure(message: "The actual autosave file is absent, changing or malformed: " + stage)
        }
        let record: [String: Any] = [
            "stage": stage, "base64": bytes.base64EncodedString(), "sha256": digest(bytes),
            "byteCount": bytes.count, "observedUnixTime": Date().timeIntervalSince1970,
            "observedUptime": ProcessInfo.processInfo.systemUptime,
            "fileModificationUnixTime": modified.timeIntervalSince1970,
            "documentID": id, "revision": revision, "blockID": blockID,
            "enabled": enabled, "source": source
        ]
        return (bytes, object, record)
    }

    @MainActor
    private func verifyAutosave(_ document: URL, firstSavedBytes: Data, source: String,
                                app: XCUIApplication, output: EvidenceState) throws
        -> (bytes: Data, receipt: [String: Any]) {
        let initial = try autosaveObservation(document, stage: "initial-save")
        try require(initial.bytes == firstSavedBytes && initial.record["enabled"] as? Bool == true,
                    "The first system save did not retain the enabled point")
        guard let documentID = initial.record["documentID"] as? String,
              let blockID = initial.record["blockID"] as? String else {
            throw WorkflowFailure(message: "Missing initial autosave document identities")
        }
        let windows = app.windows.containing(.any, identifier: "workspace.insert")
        try require(windows.count == 1 && app.state == .runningForeground,
                    "Autosave must begin in the single open foreground point workspace")
        // This is the existing source-backed accessibility label of the visible
        // Toggle, scoped to its actual document window (never the Touch Bar).
        let controls = windows.firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "启用二维图像"))
        try require(controls.count == 1, "The point document must have exactly one enablement toggle")
        let toggle = controls.firstMatch
        // Editing can bring the lower text view to the top of the compact
        // scroll view. Scroll within the same block to expose its header.
        if !toggle.isHittable {
            let editor = windows.firstMatch.scrollViews.containing(.textField, identifier: "workspace.block.title").firstMatch
            try require(editor.exists, "The compact point editor is missing")
            for _ in 0..<4 {
                if toggle.isHittable { break }
                editor.scroll(byDeltaX: 0, deltaY: 240)
            }
        }
        try require(toggle.isHittable && toggle.isEnabled, "The point block enablement toggle is not actionable")
        var observations = [initial.record]
        var events: [[String: Any]] = []
        var receipt: [String: Any] = [
            "schemaVersion": 1, "kind": "axiom-native-autosave",
            "test": "testTypedCurvesIntersectionsSaveAndReopen", "documentPath": document.path,
            "status": "running", "currentStep": "initial-save", "waitTimeoutSeconds": 90,
            "manualSaveAfterInitial": false, "windowClosedBeforeRestored": false,
            "control": ["label": toggle.label, "elementType": toggle.elementType.rawValue],
            "observations": observations, "events": events
        ]
        try retainAutosave(receipt, output: output)
        do {
            try capture("13-autosave-initial", app: app, output: output)
            events.append(["kind": "click-enabled-toggle", "targetEnabled": false,
                           "issuedUnixTime": Date().timeIntervalSince1970,
                           "issuedUptime": ProcessInfo.processInfo.systemUptime])
            receipt["events"] = events
            receipt["currentStep"] = "waiting-disabled-autosave"
            try retainAutosave(receipt, output: output)
            toggle.click()
            try waitForAutosave(document, enabled: false, source: source,
                                documentID: documentID, blockID: blockID)
            try require(windows.count == 1 && app.state == .runningForeground,
                        "The document closed or left the foreground before disabled autosave")
            let disabled = try autosaveObservation(document, stage: "disabled-autosave")
            try validateAutosaveState(disabled.object, initial: initial.object, enabled: false)
            try require(disabled.bytes != initial.bytes, "The disabled edit did not change actual disk bytes")
            observations.append(disabled.record)
            receipt["observations"] = observations
            receipt["currentStep"] = "disabled-autosaved"
            try retainAutosave(receipt, output: output)
            try capture("13-autosave-disabled", app: app, output: output)

            events.append(["kind": "command-z", "targetEnabled": true,
                           "issuedUnixTime": Date().timeIntervalSince1970,
                           "issuedUptime": ProcessInfo.processInfo.systemUptime])
            receipt["events"] = events
            receipt["currentStep"] = "waiting-restored-autosave"
            try retainAutosave(receipt, output: output)
            app.typeKey("z", modifierFlags: .command)
            try waitForAutosave(document, enabled: true, source: source,
                                documentID: documentID, blockID: blockID)
            try require(windows.count == 1 && app.state == .runningForeground,
                        "The document closed or left the foreground before Undo autosave")
            let restored = try autosaveObservation(document, stage: "restored-autosave")
            try validateAutosaveState(restored.object, initial: initial.object, enabled: true)
            try require(restored.bytes != disabled.bytes, "Undo did not change actual disk bytes")
            observations.append(restored.record)
            receipt["observations"] = observations
            receipt["status"] = "awaiting-reopen"
            receipt["currentStep"] = "restored-autosaved"
            try retainAutosave(receipt, output: output)
            try capture("13-autosave-restored", app: app, output: output)
            return (restored.bytes, receipt)
        } catch {
            receipt["status"] = "failed"
            receipt["applicationStateAtFailure"] = String(describing: app.state)
            receipt["error"] = String(describing: error)
            if let last = try? autosaveObservation(document, stage: "failure") {
                receipt["lastDiskObservation"] = last.record
            }
            try? retainAutosave(receipt, output: output)
            throw error
        }
    }

    @MainActor
    private func waitForAutosave(_ document: URL, enabled: Bool, source: String,
                                 documentID: String, blockID: String) throws {
        // Read-only polling. The product remains foreground and open; this
        // test never calls snapshot, writer, save, or a helper operation here.
        let predicate = NSPredicate { _, _ in
            guard let bytes = try? Data(contentsOf: document), bytes.count <= 1_048_576,
                  let value = try? JSONSerialization.jsonObject(with: bytes),
                  let object = value as? [String: Any], object["id"] as? String == documentID,
                  let blocks = object["blocks"] as? [[String: Any]], blocks.count == 1 else { return false }
            return blocks[0]["id"] as? String == blockID &&
                   blocks[0]["source"] as? String == source &&
                   blocks[0]["enabled"] as? Bool == enabled
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        try require(XCTWaiter.wait(for: [expectation], timeout: 90) == .completed,
                    "The open document did not autosave enabled=\(enabled) within 90 seconds")
    }

    @MainActor
    private func validateAutosaveState(_ actual: [String: Any], initial: [String: Any], enabled: Bool) throws {
        guard var blocks = actual["blocks"] as? [[String: Any]], blocks.count == 1,
              blocks[0]["enabled"] as? Bool == enabled else {
            throw WorkflowFailure(message: "The autosaved enablement state differs")
        }
        var normalized = actual, original = initial
        normalized.removeValue(forKey: "revision"); original.removeValue(forKey: "revision")
        blocks[0]["enabled"] = true
        normalized["blocks"] = blocks
        try require(NSDictionary(dictionary: normalized).isEqual(to: original),
                    "Autosave changed source, identity, coordinates, viewport or another document field")
    }

    @MainActor
    private func retainAutosave(_ receipt: [String: Any], output: EvidenceState) throws {
        output.files["AutosaveResults.json"] = try JSONSerialization.data(
            withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
    }

    @MainActor
    private func sourceValue(_ editor: XCUIElement) throws -> String {
        guard let value = editor.value as? String, !value.isEmpty else {
            throw WorkflowFailure(message: "The actual point source editor is empty")
        }
        return value
    }

    @MainActor
    private func keyboardPointTrace(app: XCUIApplication, canvas: XCUIElement) throws -> [Double] {
        try wait(canvas, predicate: "label == %@", argument: "二维数学图像，1 个图形分量",
                 message: "The point trace has no single rendered component")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false",
                 message: "The point trace was requested before rendering finished")
        // Focus an empty visible canvas location, not an editor or a point
        // with a click action. The Right key then traces the real component.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.05)).click()
        try wait(canvas, predicate: "value == %@", argument: "尚未选择追踪点",
                 message: "The blank area retained a stale pointer trace before keyboard input")
        app.typeKey(.rightArrow, modifierFlags: [])
        try wait(canvas, predicate: "value BEGINSWITH %@", argument: "交互点，x 等于 ",
                 message: "Keyboard tracing did not publish accessible point coordinates")
        guard let value = canvas.value as? String else {
            throw WorkflowFailure(message: "The point Canvas has no coordinate accessibility value")
        }
        let parts = value.components(separatedBy: "，")
        guard parts.count == 3, parts[0] == "交互点", parts[1].hasPrefix("x 等于 "),
              parts[2].hasPrefix("y 等于 "), let x = Double(parts[1].dropFirst(5)),
              let y = Double(parts[2].dropFirst(5)), x.isFinite, y.isFinite else {
            throw WorkflowFailure(message: "Cannot read actual traced coordinates: " + value)
        }
        return [x,y]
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
        let row = app.windows.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND (label == %@ OR value == %@)",
            "workspace.block.row.", title, title)).firstMatch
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
        if element("workspace.plot2d.canvas", app).waitForExistence(timeout: 3) { return }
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
    private func save(_ document: URL, app: XCUIApplication, output: EvidenceState, evidencePrefix: String = "03") throws {
        app.typeKey("s", modifierFlags: .command)
        let panel = app.sheets["save-panel"].firstMatch
        try require(panel.waitForExistence(timeout: 15), "The real NSSavePanel did not appear")
        let name = panel.textFields["saveAsNameTextField"].firstMatch
        let save = panel.buttons["OKButton"].firstMatch
        try require(name.waitForExistence(timeout: 10) && name.isHittable, "NSSavePanel filename field could not be located")
        replace(name, with: document.lastPathComponent)
        try wait(name, predicate: "value == %@", argument: document.lastPathComponent,
                 message: "The native filename field did not preserve the requested file name")
        try goTo(document.deletingLastPathComponent(), app: app, output: output, step: "\(evidencePrefix)-location")
        try require(name.exists && name.isHittable, "The native save panel did not regain focus")
        try require(name.value as? String == document.lastPathComponent, "Changing directories altered the file name")
        try capture("\(evidencePrefix)-system-save-panel", app: app, output: output)
        try require(save.exists && save.isEnabled && save.isHittable, "Native Save button is unavailable")
        save.click()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: document.path) }, object: nil)
        try require(XCTWaiter.wait(for: [saved], timeout: 20) == .completed, "The native document writer did not create the file")
        try wait(save, predicate: "exists == false", message: "Save panel remained open")
    }

    @MainActor
    private func open(_ document: URL, app: XCUIApplication, output: EvidenceState, evidencePrefix: String = "04") throws {
        app.typeKey("o", modifierFlags: .command)
        let open = app.windows["open-panel"].buttons["OKButton"].firstMatch
        try require(open.waitForExistence(timeout: 15), "The real NSOpenPanel did not appear")
        try goTo(document, app: app, output: output, step: "\(evidencePrefix)-location")
        try capture("\(evidencePrefix)-system-open-panel", app: app, output: output)
        if open.exists {
            try require(open.isEnabled && open.isHittable, "The UI-saved file is not selectable in NSOpenPanel")
            open.click()
        }
        try wait(open, predicate: "exists == false", message: "Open panel remained open")
        try require(element("workspace.insert", app).waitForExistence(timeout: 20), "The native document reader did not open the saved workspace")
    }

    @MainActor
    private func goTo(_ url: URL, app: XCUIApplication, output: EvidenceState, step: String) throws {
        // Path completion may use the Return key without an explicit Go button.
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(url.path)
        try capture(step, app: app, output: output)
        let go = app.windows.buttons["Go"].firstMatch
        if go.exists && go.isHittable && go.isEnabled {
            go.click()
        } else {
            app.typeKey(.return, modifierFlags: [])
        }
        try wait(go, predicate: "exists == false", message: "The system path field did not accept the requested location")
    }

    @MainActor
    private func inspectCanvas(_ name: String, app: XCUIApplication, output: EvidenceState) throws -> [String: Any] {
        let canvas = element("workspace.plot2d.canvas", app)
        try require(canvas.waitForExistence(timeout: 30), "The actual 2D Canvas is absent")
        try wait(canvas, predicate: "label == %@", argument: "二维数学图像，2 个图形分量", message: "The plot renderer did not produce both curves")
        try wait(element("workspace.plot2d.rendering", app), predicate: "exists == false", message: "The plot renderer did not finish")
        try toggleSamplingDetails(app, show: true)
        let samplingDisclaimer = "Finite adaptive samples cannot prove continuity or resolve all narrow features."
        let diagnostics = app.staticTexts.matching(identifier: "workspace.plot2d.diagnostic").allElementsBoundByIndex.map {
            $0.label.isEmpty ? ($0.value as? String ?? "") : $0.label
        }.sorted()
        try require(diagnostics == ["学生抛物线：" + samplingDisclaimer, "学生直线：" + samplingDisclaimer].sorted(),
                    "The renderer's actual diagnostics differ from the two fixed sampling limitations")
        try toggleSamplingDetails(app, show: false)
        try require(!element("workspace.plot2d.interaction-error", app).exists, "The plot interaction reported an error")
        try require(canvas.frame.width >= 180 && canvas.frame.height >= 350,
                    "The visible Canvas is too small to inspect both curves with diagnostics present")
        let region = element("workspace.plot2d.errors", app)
        try require(region.exists && !canvas.frame.intersects(region.frame),
                    "The diagnostic area overlaps the interactive plot")
        let screenshot = canvas.screenshot()
        let bytes = screenshot.pngRepresentation
        output.files[name + ".png"] = bytes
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
        func frame(_ rectangle: CGRect) -> [Double] {
            [Double(rectangle.minX), Double(rectangle.minY), Double(rectangle.width), Double(rectangle.height)]
        }
        return ["windowFrame": frame(app.windows.firstMatch.frame), "canvasFrame": frame(canvas.frame),
                "diagnosticFrame": frame(region.frame),
                "png": name + ".png", "pngSHA256": digest(bytes), "pixelWidth": bitmap.pixelsWide,
                "pixelHeight": bitmap.pixelsHigh, "probes": probes, "viewport": [-10, 10, -10, 10], "diagnostics": diagnostics,
                "reference": "independent equations y=(x*x-4)/2 and y=x+2; default #0A84FF parabola and #FF9500 line"]
    }

    @MainActor
    private func capture(_ name: String, app: XCUIApplication, output: EvidenceState) throws {
        let screenshot = app.screenshot()
        output.files[name + ".png"] = screenshot.pngRepresentation
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        let tree = app.debugDescription
        output.files[name + "-accessibility.txt"] = Data(tree.utf8)
        let accessibility = XCTAttachment(string: tree)
        accessibility.name = name + "-accessibility"; accessibility.lifetime = .keepAlways; add(accessibility)
    }

    @MainActor
    private func element(_ identifier: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func replace(_ field: XCUIElement, with value: String) {
        if value.count > 12 && field.identifier == "formula.source.input" {
            typeLongSource(value, into: field)
            return
        }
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

    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    @MainActor
    private func write(_ receipt: [String: Any], to output: EvidenceState) throws {
        output.files["UIResults.json"] = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
    }
}
