import AppKit
import CoreFoundation
import CryptoKit
import Foundation
import UniformTypeIdentifiers
import XCTest
import XCUIAutomation

/// A separate UI target. Its input is the file already saved by the original
/// student test. It never writes a workspace file or supplies formula answers.
final class FinderWorkflowUITests: XCTestCase {
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    @MainActor private final class Evidence {
        var files: [String: Data] = [:]
        var receipt: [String: Any] = [:]
        var launchedApp = false
        var documentIsOpen = false
        var ownedWindow: XCUIElement?

        func retain() throws {
            files["FinderUIResults.json"] = try JSONSerialization.data(
                withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
        }

        func export() throws {
            try retain()
            let entries = files.keys.sorted().compactMap { name -> [String: String]? in
                guard let data = files[name] else { return nil }
                return ["name": name, "base64": data.base64EncodedString(),
                        "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()]
            }
            let envelope: [String: Any] = [
                "format": "io.github.airanluo-dot.Axiom.finder-evidence", "version": 1, "files": entries]
            let bytes = try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys])
            XCTContext.runActivity(named: "Export original Finder UI evidence") { activity in
                let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
                attachment.name = "AxiomFinderEvidence"
                attachment.lifetime = .keepAlways
                activity.add(attachment)
            }
        }
    }

    @MainActor
    func testRevealUIWrittenDocumentAndReopenFromFinder() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let appURL = try absoluteURL(environment["AXIOM_FINDER_APP_PATH"], name: "app")
        let document = try absoluteURL(environment["AXIOM_FINDER_DOCUMENT_PATH"], name: "document")
        let studentReceipt = try absoluteURL(environment["AXIOM_FINDER_STUDENT_RECEIPT"], name: "student receipt")
        let original = try Data(contentsOf: document)
        let studentBytes = try Data(contentsOf: studentReceipt)
        let student = try JSONSerialization.jsonObject(with: studentBytes) as? [String: Any]
        try require(student?["test"] as? String == "testTypedCurvesIntersectionsSaveAndReopen" &&
                    student?["status"] as? String == "passed" &&
                    student?["nativeUIExecuted"] as? Bool == true,
                    "The original student UI flow must already have produced a passed receipt")
        try require(student?["appPath"] as? String == appURL.path &&
                    student?["documentPath"] as? String == document.path &&
                    student?["savedDocumentSHA256"] as? String == digest(original) &&
                    student?["reopenedDocumentSHA256"] as? String == digest(original),
                    "The input does not match the UI-saved file and actual app")
        let before = try fileObservation(document)
        let savedObject = try JSONSerialization.jsonObject(with: original) as? [String: Any]
        let savedBlocks = savedObject?["blocks"] as? [[String: Any]] ?? []
        let rowIDs = savedBlocks.compactMap { ($0["id"] as? String).map { "workspace.block.row." + $0 } }
        try require(rowIDs.count == 2 && Set(rowIDs).count == 2,
                    "The UI-saved input must retain two distinct original block identities")
        let app = XCUIApplication(url: appURL)
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let output = Evidence()
        output.receipt = [
            "schemaVersion": 1, "kind": "axiom-native-finder-workflow",
            "test": "testRevealUIWrittenDocumentAndReopenFromFinder",
            "testIdentifier": "FinderWorkflowUITests/testRevealUIWrittenDocumentAndReopenFromFinder()",
            "status": "running", "nativeUIExecuted": false,
            "appPath": appURL.path, "documentPath": document.path,
            "inputOrigin": "existing-original-student-ui-save",
            "studentReceiptSHA256": digest(studentBytes),
            "beforeFile": before, "testWroteDocument": false, "testWrotePasteboard": false,
            "defaultAssociationModified": false, "physicalMacAcceptance": "pending",
            "fullVisualReview": "pending", "selections": [], "actions": []
        ]
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-appearance", "light", "-localAIEnabled", "NO"]
        let finish: @Sendable () async throws -> Void = { @MainActor [app, output] in
            if output.launchedApp && app.state != .notRunning {
                let owned = output.ownedWindow
                if output.documentIsOpen, let owned, owned.exists {
                    output.files["99-final-app-state.png"] = owned.screenshot().pngRepresentation
                    output.files["99-final-app-state-accessibility.txt"] = Data(owned.debugDescription.utf8)
                }
                let remaining = app.windows.containing(.any, identifier: "workspace.insert").count
                let ownCount = owned?.exists == true ? 1 : 0
                output.receipt["otherWorkspaceWindowsAtTeardown"] = max(0, remaining - ownCount)
                if remaining == ownCount {
                    app.terminate()
                    output.receipt["launchedAppTerminated"] = true
                } else {
                    // Restored windows are not ours to close. Preserve them
                    // rather than terminating the complete application.
                    output.receipt["launchedAppTerminated"] = false
                }
            }
            try output.export()
        }
        addTeardownBlock(finish)
        do {
            try step("launch-empty-workspace", output)
            app.launch()
            output.launchedApp = true
            try require(app.wait(for: .runningForeground, timeout: 30), "The configured Axiom app did not launch")
            output.receipt["nativeUIExecuted"] = true
            output.receipt["initialApp"] = try actualApp(appURL)
            let panel = app.windows["open-panel"].firstMatch
            let hasLaunchPanel = panel.waitForExistence(timeout: 4)
            let windows = app.windows.containing(.any, identifier: "workspace.insert")
            let priorTitles = windows.allElementsBoundByIndex.map(\.title)
            let priorCount = windows.count
            if hasLaunchPanel {
                let newDocument = panel.buttons["NewDocumentButton"].firstMatch
                try require(newDocument.waitForExistence(timeout: 10) && newDocument.isHittable,
                            "The real launch panel has no New Document button")
                output.receipt["newDocumentCommand"] = "NSOpenPanel.NewDocumentButton"
                newDocument.click()
                try wait(panel, predicate: "exists == false", message: "New Document did not close the panel")
            } else {
                // Always create our own empty document, including when the
                // actual previous UI run restored one or more saved windows.
                output.receipt["newDocumentCommand"] = "command-n"
                app.typeKey("n", modifierFlags: .command)
            }
            try wait(windows, predicate: "count == \(priorCount + 1)",
                     message: "The real New command did not add one document window")
            let added = windows.allElementsBoundByIndex.filter { !priorTitles.contains($0.title) }
            try require(added.count == 1 && !added[0].title.isEmpty,
                        "The newly created document window cannot be uniquely identified")
            let emptyTitle = added[0].title
            let emptyMatches = windows.matching(NSPredicate(format: "title == %@", emptyTitle))
            try require(emptyMatches.count == 1, "The new empty window title is ambiguous")
            let emptyWindow = emptyMatches.firstMatch
            try require(element("workspace.insert", emptyWindow).waitForExistence(timeout: 20) &&
                        emptyWindow.buttons["新建表达式"].firstMatch.exists,
                        "The new owned window must be empty")
            output.ownedWindow = emptyWindow
            output.documentIsOpen = true
            output.receipt["newWindow"] = ["title": emptyTitle, "priorWorkspaceCount": priorCount,
                                          "afterNewWorkspaceCount": windows.count]
            try step("unsaved-menu-control", output)
            let disabled = try revealMenu(app)
            output.receipt["unsavedMenu"] = menuObservation(disabled)
            try captureWindow("00-unsaved-menu", emptyWindow, output)
            try require(!disabled.isEnabled, "Reveal in Finder must be disabled for an unsaved workspace")
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey("w", modifierFlags: .command)
            try wait(emptyWindow, predicate: "exists == false", message: "The owned empty window did not close")
            try wait(windows, predicate: "count == \(priorCount)",
                     message: "Closing the owned empty window changed other document windows")
            output.documentIsOpen = false
            output.ownedWindow = nil

            // This setup open is explicitly separate from the later Finder
            // double-click. It opens only the original UI-produced file.
            try step("setup-open-existing-ui-file", output)
            try openForSetup(document, app, output)
            let savedWindow = try originalStudentWindow(app, rowIDs)
            output.ownedWindow = savedWindow
            output.documentIsOpen = true
            output.receipt["setupWindow"] = ["title": savedWindow.title, "originalRowIdentifiers": rowIDs]
            try focusOriginalRow(rowIDs[0], savedWindow)
            output.receipt["setupOpenMethod"] = "command-o/system-open-panel/setup-only"
            try require(try Data(contentsOf: document) == original, "Setup opening changed the original bytes")

            try step("reveal-to-finder", output)
            let savedMenu = try revealMenu(app)
            output.receipt["savedMenu"] = menuObservation(savedMenu)
            try captureWindow("02-saved-reveal-menu", savedWindow, output)
            try require(savedMenu.isEnabled && savedMenu.isHittable, "The saved document cannot be revealed")
            recordAction("reveal-to-finder", "native-file-menu", output)
            savedMenu.click()
            try require(finder.wait(for: .runningForeground, timeout: 20), "The menu did not bring Finder forward")
            var selections: [[String: Any]] = []
            let firstTarget = try finderTarget(finder, document)
            selections.append(try selectAndCopyFile("revealed", firstTarget, finder, document, before))
            output.receipt["selections"] = selections
            try captureWindow("03-finder-selection", firstTarget.window, output)
            try output.retain()

            app.activate()
            try require(app.wait(for: .runningForeground, timeout: 10), "The owned Axiom window did not become active")
            try step("close-axiom-window", output)
            try focusOriginalRow(rowIDs[0], savedWindow)
            let beforeCloseCount = windows.count
            recordAction("close-axiom-window", "command-w", output)
            app.typeKey("w", modifierFlags: .command)
            try wait(savedWindow, predicate: "exists == false", message: "The bound saved Axiom window did not close")
            try wait(windows, predicate: "count == \(beforeCloseCount - 1)",
                     message: "Closing the bound file changed the other document windows")
            output.documentIsOpen = false
            output.ownedWindow = nil
            output.receipt["savedWindowClosed"] = true
            try require(try Data(contentsOf: document) == original, "Closing the file changed its bytes")

            finder.activate()
            try require(finder.wait(for: .runningForeground, timeout: 10), "Finder did not regain focus")
            try step("finder-double-click", output)
            let target = try finderTarget(finder, document)
            let confirmedSelection = try selectAndCopyFile("before-double-click", target, finder, document, before)
            selections.append(confirmedSelection)
            output.receipt["selections"] = selections
            try captureWindow("04-before-double-click", target.window, output)
            let clickTarget = elementObservation(target.item)
            try require(sameClickTarget(confirmedSelection["selectionTarget"] as? [String: Any] ?? [:], clickTarget),
                        "The double-click target changed after its actual file URL was confirmed")
            output.receipt["handlersBeforeClick"] = handlerObservation(document, expected: appURL)
            output.receipt["doubleClick"] = [
                "method": "doubleClick", "target": clickTarget,
                "finderForeground": true, "issuedUptime": ProcessInfo.processInfo.systemUptime]
            recordAction("finder-double-click", "doubleClick", output)
            try output.retain()
            target.item.doubleClick()

            output.receipt["handlersImmediatelyAfterClick"] = handlerObservation(document, expected: appURL)
            let activated = app.wait(for: .runningForeground, timeout: 30)
            output.receipt["handlersAfterClick"] = handlerObservation(document, expected: appURL)
            output.receipt["foregroundWait"] = ["state": "runningForeground", "timeoutSeconds": 30,
                                                "completed": activated]
            // Retain the same already-verified Finder window on a failed wait.
            // Never activate another app or capture unrelated restored windows.
            if !activated && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" &&
                target.window.exists {
                do {
                    try captureWindow("98-after-double-click-finder", target.window, output)
                } catch {
                    output.receipt["postClickCaptureError"] = String(describing: error)
                }
            }
            try output.retain()
            try require(activated, "Finder double-click did not activate the configured Axiom application")
            output.receipt["reopenedApp"] = try actualApp(appURL)
            let reopenedWindow = try originalStudentWindow(app, rowIDs)
            output.ownedWindow = reopenedWindow
            output.documentIsOpen = true
            output.receipt["reopenedWindow"] = ["title": reopenedWindow.title, "originalRowIdentifiers": rowIDs]
            try step("read-opened-sources-and-intersections", output)
            try focusOriginalRow(rowIDs[0], reopenedWindow)
            try show2D(reopenedWindow)
            let definitions = [("学生抛物线", "y=(x²−4)/2"), ("学生直线", "y=x+2")]
            var sources: [[String: String]] = []
            for (title, expected) in definitions {
                let source = try selectedSource(title, expected: expected, reopenedWindow)
                sources.append(["title": title, "source": source])
                output.receipt["observedSources"] = sources
                try output.retain()
                try require(source == expected, "Finder-reopened formula differs for " + title)
            }
            _ = try selectedSource("学生抛物线", expected: "y=(x²−4)/2", reopenedWindow)
            output.receipt["intersectionLabels"] = try verifyIntersections(reopenedWindow)
            let canvas = element("workspace.plot2d.canvas", reopenedWindow)
            try wait(canvas, predicate: "label == %@", argument: "二维数学图像，2 个图形分量",
                     message: "Finder reopening did not render both graph components")
            output.receipt["canvasLabel"] = canvas.label
            try captureWindow("05-reopened-axiom", reopenedWindow, output)

            // Reveal the document that actually reopened, binding its active
            // native document URL to the selected original file once more.
            try step("reveal-opened-document-again", output)
            let reopenedMenu = try revealMenu(app)
            try require(reopenedMenu.isEnabled && reopenedMenu.isHittable, "The reopened document has no file URL")
            recordAction("reveal-opened-document-again", "native-file-menu", output)
            reopenedMenu.click()
            try require(finder.wait(for: .runningForeground, timeout: 20), "The reopened document did not reveal in Finder")
            let reopenedTarget = try finderTarget(finder, document)
            selections.append(try selectAndCopyFile("reopened-document", reopenedTarget, finder, document, before))
            output.receipt["selections"] = selections
            try captureWindow("06-revealed-after-reopen", reopenedTarget.window, output)
            output.receipt["afterFile"] = try fileObservation(document)
            try require(try Data(contentsOf: document) == original, "Finder workflow changed the original file")
            try require(sameFile(output.receipt["afterFile"] as? [String: Any] ?? [:], before),
                        "The original file identity changed during the Finder workflow")
            output.receipt["completedSteps"] = [
                "unsaved-menu-control", "setup-open-existing-ui-file", "reveal-to-finder",
                "close-axiom-window", "finder-double-click", "read-opened-sources-and-intersections",
                "reveal-opened-document-again", "preserve-original-file"]
            app.activate()
            try require(app.wait(for: .runningForeground, timeout: 10), "Axiom did not regain focus to close its verified window")
            try focusOriginalRow(rowIDs[0], reopenedWindow)
            let finalCloseCount = windows.count
            app.typeKey("w", modifierFlags: .command)
            try wait(reopenedWindow, predicate: "exists == false", message: "The bound verified document did not close")
            try wait(windows, predicate: "count == \(finalCloseCount - 1)",
                     message: "Closing the verified file changed other document windows")
            output.documentIsOpen = false
            output.ownedWindow = nil
            output.receipt["currentStep"] = "complete"
            output.receipt["status"] = "passed"
            try output.retain()
        } catch {
            output.receipt["status"] = "failed"
            output.receipt["error"] = String(describing: error)
            output.receipt["applicationStateAtFailure"] = String(describing: app.state)
            output.receipt["handlersAtFailure"] = handlerObservation(document, expected: appURL)
            try? output.retain()
            throw error
        }
    }

    @MainActor
    private func originalStudentWindow(_ app: XCUIApplication, _ rowIDs: [String]) throws -> XCUIElement {
        // Titles and formula text alone can match another restored document.
        // Bind both original file block IDs within the same native window.
        let matches = app.windows.containing(.staticText, identifier: rowIDs[0])
            .containing(.staticText, identifier: rowIDs[1])
        try wait(matches, predicate: "count == 1",
                 message: "The exact UI-saved document did not open in one unambiguous window")
        let window = matches.firstMatch
        let rows = window.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "workspace.block.row."))
        try require(rows.allElementsBoundByIndex.map(\.identifier).sorted() == rowIDs.sorted(),
                    "The selected window does not contain the original two saved block identities")
        try require(element("workspace.insert", window).exists,
                    "The identified saved document has no native workspace")
        return window
    }

    @MainActor
    private func focusOriginalRow(_ identifier: String, _ window: XCUIElement) throws {
        let row = window.staticTexts.matching(identifier: identifier).firstMatch
        try require(row.waitForExistence(timeout: 10) && row.isHittable,
                    "The bound document row cannot receive the native focus click")
        row.click()
    }

    @MainActor
    private func selectAndCopyFile(_ stage: String, _ target: (window: XCUIElement, item: XCUIElement),
                                   _ finder: XCUIApplication, _ expected: URL,
                                   _ beforeFile: [String: Any]) throws -> [String: Any] {
        // The previous Finder selection does not identify this candidate.
        // Select this exact element, then ask Finder to provide its real URL.
        // Do not retain its name/window or open it until that URI is verified.
        let before = elementObservation(target.item)
        try require(target.window.exists && target.item.exists && target.item.isHittable,
                    "The proposed Finder selection target is no longer visible")
        let issued = ProcessInfo.processInfo.systemUptime
        target.item.click()
        let completed = ProcessInfo.processInfo.systemUptime
        var selected = try copySelectedFile(stage, finder, expected, beforeFile)
        let after = elementObservation(target.item)
        try require(sameClickTarget(before, after),
                    "The candidate element changed while its selection was being confirmed")
        selected["selectionMethod"] = "singleClick-on-bound-finder-target"
        selected["selectionIssuedUptime"] = issued
        selected["selectionCompletedUptime"] = completed
        selected["selectionTargetBefore"] = before
        selected["selectionTarget"] = after
        return selected
    }

    private func sameClickTarget(_ first: [String: Any], _ second: [String: Any]) -> Bool {
        ["identifier", "label", "title"].allSatisfy {
            first[$0] is String && first[$0] as? String == second[$0] as? String
        } && first["frame"] as? [Double] == second["frame"] as? [Double]
          && first["hittable"] as? Bool == true && second["hittable"] as? Bool == true
    }

    @MainActor
    private func copySelectedFile(_ stage: String, _ finder: XCUIApplication,
                                  _ expected: URL, _ beforeFile: [String: Any]) throws -> [String: Any] {
        try require(finder.state == .runningForeground &&
                    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
                    "Only the foreground Finder can supply the selected file")
        let before = NSPasteboard.general.changeCount
        let issued = ProcessInfo.processInfo.systemUptime
        finder.typeKey("c", modifierFlags: .command)
        let deadline = Date().addingTimeInterval(5)
        while NSPasteboard.general.changeCount <= before && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        let after = NSPasteboard.general.changeCount
        try require(after > before, "Finder did not replace the pasteboard after the real Copy command")
        let items = NSPasteboard.general.pasteboardItems ?? []
        let values = items.compactMap { $0.string(forType: .fileURL) }
        try require(items.count == 1 && values.count == 1,
                    "Finder Copy must supply exactly one real public.file-url item")
        guard let raw = values.first, let url = URL(string: raw), url.isFileURL else {
            throw Failure(message: "Finder supplied no valid file URL")
        }
        // Never retain an unrelated clipboard URL or content. A mismatch is a
        // failure, not a reason to write expected data into the pasteboard.
        try require(url.standardizedFileURL.absoluteString == expected.standardizedFileURL.absoluteString,
                    "Finder selected another URI")
        let state = try fileObservation(url)
        try require(sameFile(state, beforeFile), "Finder selection has a different file identity or bytes")
        let resolution = try copiedURLResolution(raw, expected: expected, beforeFile: beforeFile)
        try require(NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
                    "Another application became active during the Finder Copy observation")
        return ["stage": stage, "method": "finder-command-c-public.file-url",
                "finderForeground": true, "fileURL": raw,
                "standardizedFileURL": url.standardizedFileURL.absoluteString,
                "nativeURLResolution": resolution,
                "itemCount": items.count, "fileURLCount": values.count,
                "pasteboardTypes": items[0].types.map(\.rawValue),
                "pasteboardChangeCountBefore": before, "pasteboardChangeCountAfter": after,
                "copyIssuedUptime": issued, "observedUptime": ProcessInfo.processInfo.systemUptime,
                "copiedURLStringBytes": Data(raw.utf8).count,
                "copiedURLStringSHA256": digest(Data(raw.utf8)), "testWrotePasteboard": false,
                "file": state]
    }

    /// Keep Finder's original URI bytes, while resolving a file-reference URL
    /// through public Core Foundation APIs. The reference is a same-run
    /// observation only, never a persistent locator or an invented inode URL.
    private func copiedURLResolution(_ raw: String, expected: URL,
                                     beforeFile: [String: Any]) throws -> [String: Any] {
        guard let copied = CFURLCreateWithString(kCFAllocatorDefault, raw as CFString, nil) else {
            throw Failure(message: "The copied file URL could not be represented by Core Foundation")
        }
        var pathError: Unmanaged<CFError>?
        let pathResult = CFURLCreateFilePathURL(kCFAllocatorDefault, copied, &pathError)
        let pathErrorText = pathError.map { String(describing: $0.takeRetainedValue()) }
        guard let pathResult else {
            throw Failure(message: "The copied file URL did not resolve to a reachable path: " +
                          (pathErrorText ?? "no native error detail"))
        }
        let pathReference = pathResult.takeRetainedValue()
        guard !CFURLIsFileReferenceURL(pathReference),
              let resolved = URL(string: CFURLGetString(pathReference) as String), resolved.isFileURL else {
            throw Failure(message: "Core Foundation returned no actual local file path")
        }
        let resolvedFile = try fileObservation(resolved)
        try require(resolved.standardizedFileURL.absoluteString == expected.standardizedFileURL.absoluteString &&
                    sameFile(resolvedFile, beforeFile),
                    "The native file-reference resolution selected another path, identity or bytes")
        let isReference = CFURLIsFileReferenceURL(copied)
        var observation: [String: Any] = [
            "method": "CFURLCreateFilePathURL", "isFileReference": isReference,
            "resolvedFileURL": resolved.standardizedFileURL.absoluteString, "file": resolvedFile]
        if isReference {
            var referenceError: Unmanaged<CFError>?
            let referenceResult = CFURLCreateFileReferenceURL(kCFAllocatorDefault, pathReference, &referenceError)
            let referenceErrorText = referenceError.map { String(describing: $0.takeRetainedValue()) }
            guard let referenceResult else {
                throw Failure(message: "The resolved file could not produce its native reference: " +
                              (referenceErrorText ?? "no native error detail"))
            }
            let roundTrip = referenceResult.takeRetainedValue()
            let roundTripString = CFURLGetString(roundTrip) as String
            try require(CFURLIsFileReferenceURL(roundTrip) && roundTripString == raw,
                        "The copied reference does not match the native reference of the resolved file")
            observation["roundTripMethod"] = "CFURLCreateFileReferenceURL"
            observation["roundTripFileReferenceURL"] = roundTripString
        }
        return observation
    }

    @MainActor
    private func finderTarget(_ finder: XCUIApplication, _ document: URL)
        throws -> (window: XCUIElement, item: XCUIElement) {
        let names = [document.lastPathComponent, document.deletingPathExtension().lastPathComponent]
        let predicate = NSPredicate(format: "label IN %@ OR title IN %@ OR identifier IN %@", names, names, names)
        // Different Finder view modes expose the filename through different
        // public element roles. Ambiguous visible names fail instead of guessing.
        for type in [XCUIElement.ElementType.cell, .image, .staticText, .any] {
            var candidates: [(XCUIElement, XCUIElement)] = []
            for window in finder.windows.allElementsBoundByIndex where window.exists {
                for item in window.descendants(matching: type).matching(predicate).allElementsBoundByIndex
                    where item.exists && item.isHittable {
                    candidates.append((window, item))
                }
            }
            if candidates.count == 1 { return candidates[0] }
            if candidates.count > 1 {
                throw Failure(message: "Finder exposes multiple visible filename targets; refusing an ambiguous double-click")
            }
        }
        throw Failure(message: "The verified Finder selection has no hittable filename element")
    }

    @MainActor
    private func revealMenu(_ app: XCUIApplication) throws -> XCUIElement {
        let file = app.menuBars.menuBarItems["File"].firstMatch
        try require(file.waitForExistence(timeout: 10) && file.isHittable, "The native File menu is unavailable")
        file.click()
        let identified = app.menuItems.matching(identifier: "workspace.reveal-in-finder").firstMatch
        let titled = app.menuItems.matching(NSPredicate(format: "title == %@ OR label == %@",
                                                       "在 Finder 中显示", "在 Finder 中显示")).firstMatch
        let item = identified.exists ? identified : titled
        try require(item.waitForExistence(timeout: 10), "The existing Reveal in Finder menu item is missing")
        return item
    }

    @MainActor
    private func openForSetup(_ document: URL, _ app: XCUIApplication, _ output: Evidence) throws {
        app.typeKey("o", modifierFlags: .command)
        let open = app.windows["open-panel"].buttons["OKButton"].firstMatch
        try require(open.waitForExistence(timeout: 15), "Setup NSOpenPanel did not appear")
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(document.path)
        try captureWindow("01-setup-open-panel", app.windows["open-panel"].firstMatch, output)
        let go = app.windows.buttons["Go"].firstMatch
        if go.exists && go.isHittable && go.isEnabled { go.click() }
        else { app.typeKey(.return, modifierFlags: []) }
        if open.exists {
            try require(open.isEnabled && open.isHittable, "The UI-saved setup file cannot be selected")
            open.click()
        }
        try wait(open, predicate: "exists == false", message: "Setup Open panel remained open")
    }

    @MainActor
    private func selectedSource(_ title: String, expected: String, _ window: XCUIElement) throws -> String {
        let row = window.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND (label == %@ OR value == %@)",
            "workspace.block.row.", title, title)).firstMatch
        try require(row.waitForExistence(timeout: 10), "Finder-reopened block is missing: " + title)
        row.click()
        let editor = window.textViews["formula.source.input"].firstMatch
        if !editor.exists {
            let toggle = element("formula.source.toggle", window)
            try require(toggle.waitForExistence(timeout: 10), "The original formula source control is missing")
            toggle.click()
        }
        try require(editor.waitForExistence(timeout: 10) && editor.isHittable,
                    "The native source editor cannot be read")
        try wait(editor, predicate: "value == %@", argument: expected, message: "The reopened source did not settle for " + title)
        guard let source = editor.value as? String else { throw Failure(message: "No actual editor source value") }
        return source
    }

    @MainActor
    private func verifyIntersections(_ window: XCUIElement) throws -> [String] {
        try require(element("workspace.analysis.report", window).waitForExistence(timeout: 45),
                    "The actual inspector analysis did not finish")
        let points = window.descendants(matching: .any).matching(identifier: "function.point.intersection")
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: points)
        try require(XCTWaiter.wait(for: [expectation], timeout: 30) == .completed,
                    "The opened document did not expose exactly two intersections")
        let actual = points.allElementsBoundByIndex.map(\.label).sorted()
        let expected = ["交点，横坐标 -2，纵坐标 0，已证明", "交点，横坐标 4，纵坐标 6，已证明"].sorted()
        try require(actual == expected, "Finder-reopened intersections differ from the independent reference")
        let inspector = element("workspace.inspector", window)
        try require(inspector.exists, "The native inspector is missing")
        for label in expected {
            let point = points.matching(NSPredicate(format: "label == %@", label)).firstMatch
            for _ in 0..<24 {
                if point.isHittable { break }
                inspector.scroll(byDeltaX: 0, deltaY: -260)
            }
            try require(point.isHittable, "An intersection cannot be brought into view")
        }
        return actual
    }

    @MainActor
    private func show2D(_ window: XCUIElement) throws {
        if element("workspace.plot2d.canvas", window).waitForExistence(timeout: 3) { return }
        let picker = element("workspace.presentation", window)
        try require(picker.waitForExistence(timeout: 15), "The reopened document has no presentation picker")
        let button = picker.buttons["二维"].firstMatch
        let radio = picker.radioButtons["二维"].firstMatch
        if button.exists { button.click() }
        else if radio.exists { radio.click() }
        else { throw Failure(message: "The actual picker has no 2D control") }
    }

    /// Distinguish an unregistered file type, a second build of this app, and
    /// a running document window that never returned to the foreground. Read
    /// only the system routing state for the already verified fixture.
    @MainActor
    private func handlerObservation(_ document: URL, expected: URL) -> [String: Any] {
        let workspace = NSWorkspace.shared
        let selected = workspace.urlForApplication(toOpen: document)
        let available = workspace.urlsForApplications(toOpen: document)
        let registered = workspace.urlsForApplications(withBundleIdentifier: "io.github.airanluo-dot.Axiom")
        let active = workspace.frontmostApplication
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.airanluo-dot.Axiom")
        let expectedPath = expected.resolvingSymlinksInPath().standardizedFileURL.path
        func matches(_ url: URL?) -> Bool {
            url?.resolvingSymlinksInPath().standardizedFileURL.path == expectedPath
        }
        func application(_ url: URL) -> [String: Any] {
            let bundle = Bundle(url: url)
            return [
                "bundleURL": url.absoluteString, "bundlePath": url.standardizedFileURL.path,
                "resolvedBundlePath": url.resolvingSymlinksInPath().standardizedFileURL.path,
                "bundleIdentifier": bundle?.bundleIdentifier ?? "",
                "executablePath": bundle?.executableURL?.standardizedFileURL.path ?? "",
                "marketingVersion": bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                "buildVersion": bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                "matchesPackagedApp": matches(url), "bundleReadable": bundle != nil]
        }
        func process(_ value: NSRunningApplication) -> [String: Any] {
            [
                "processID": Int(value.processIdentifier), "bundleIdentifier": value.bundleIdentifier ?? "",
                "bundle": value.bundleURL.map(application) ?? [:],
                "executablePath": value.executableURL?.standardizedFileURL.path ?? "",
                "active": value.isActive, "hidden": value.isHidden, "terminated": value.isTerminated,
                "finishedLaunching": value.isFinishedLaunching,
                "activationPolicy": value.activationPolicy.rawValue]
        }
        let type = try? document.resourceValues(forKeys: [.contentTypeKey])
        let category: String
        switch active?.bundleIdentifier {
        case "com.apple.finder": category = "Finder"
        case "io.github.airanluo-dot.Axiom": category = matches(active?.bundleURL) ? "packaged-Axiom" : "other-Axiom"
        case nil: category = "unknown"
        default: category = "other"
        }
        return [
            "contentType": type?.contentType?.identifier ?? "unknown",
            "hasDefaultHandler": selected != nil,
            "defaultIsPackagedApp": matches(selected),
            "defaultIsAxiom": selected.map { Bundle(url: $0)?.bundleIdentifier == "io.github.airanluo-dot.Axiom" } ?? false,
            "availableHandlerCount": available.count,
            "packagedAppIsAvailable": available.contains { matches($0) },
            "runningAxiomCount": running.count,
            "packagedAppPIDs": running.filter { matches($0.bundleURL) }.map(\.processIdentifier),
            "foreground": category, "observedUptime": ProcessInfo.processInfo.systemUptime,
            "documentPath": document.standardizedFileURL.path,
            "expectedApplication": application(expected),
            "defaultApplication": selected.map(application) ?? [:],
            "availableApplications": available.map(application),
            "registeredAxiomApplications": registered.map(application),
            "runningAxiomApplications": running.map(process),
            "frontmostApplication": active.map(process) ?? [:]
        ]
    }

    @MainActor
    private func actualApp(_ expected: URL) throws -> [String: Any] {
        guard let process = NSWorkspace.shared.frontmostApplication,
              process.bundleIdentifier == "io.github.airanluo-dot.Axiom",
              let bundle = process.bundleURL, let executable = process.executableURL else {
            throw Failure(message: "The foreground application is not the configured Axiom")
        }
        try require(bundle.resolvingSymlinksInPath().standardizedFileURL ==
                    expected.resolvingSymlinksInPath().standardizedFileURL,
                    "Finder opened another Axiom installation")
        return ["bundleIdentifier": process.bundleIdentifier ?? "", "bundlePath": bundle.path,
                "resolvedBundlePath": bundle.resolvingSymlinksInPath().standardizedFileURL.path,
                "executablePath": executable.path, "processID": Int(process.processIdentifier),
                "frontmost": true]
    }

    private func fileObservation(_ url: URL) throws -> [String: Any] {
        let path = url.standardizedFileURL.path
        let before = try FileManager.default.attributesOfItem(atPath: path)
        try require(before[.type] as? FileAttributeType == .typeRegular, "The selected file is not regular")
        let data = try Data(contentsOf: url)
        let after = try FileManager.default.attributesOfItem(atPath: path)
        guard let device = after[.systemNumber] as? NSNumber,
              let inode = after[.systemFileNumber] as? NSNumber,
              let size = after[.size] as? NSNumber,
              let originalDevice = before[.systemNumber] as? NSNumber,
              let originalInode = before[.systemFileNumber] as? NSNumber,
              let originalSize = before[.size] as? NSNumber,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let identifier = object["id"] as? String, let revision = object["revision"] as? String else {
            throw Failure(message: "The original file has no complete identity metadata")
        }
        try require(after[.type] as? FileAttributeType == .typeRegular &&
                    device == originalDevice && inode == originalInode && size == originalSize &&
                    size.intValue == data.count, "The input changed during the independent byte read")
        return ["path": path, "resolvedPath": url.resolvingSymlinksInPath().standardizedFileURL.path,
                "device": device.stringValue, "inode": inode.stringValue, "bytes": data.count,
                "sha256": digest(data), "documentID": identifier, "revision": revision]
    }

    private func sameFile(_ first: [String: Any], _ second: [String: Any]) -> Bool {
        ["path", "resolvedPath", "device", "inode", "sha256", "documentID", "revision"].allSatisfy {
            first[$0] as? String == second[$0] as? String && first[$0] is String
        } && first["bytes"] as? Int == second["bytes"] as? Int
    }

    @MainActor
    private func captureWindow(_ name: String, _ window: XCUIElement, _ output: Evidence) throws {
        // The caller supplies the owned Axiom window, its actual Open panel,
        // or the Finder window whose copied URI and file identity were proved.
        // Do not archive unrelated restored or Finder windows.
        output.files[name + ".png"] = window.screenshot().pngRepresentation
        output.files[name + "-accessibility.txt"] = Data(window.debugDescription.utf8)
        try output.retain()
    }

    @MainActor
    private func element(_ identifier: String, _ app: XCUIElement) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func menuObservation(_ item: XCUIElement) -> [String: Any] {
        ["exists": item.exists, "enabled": item.isEnabled, "identifier": item.identifier,
         "label": item.label, "title": item.title]
    }

    @MainActor
    private func elementObservation(_ item: XCUIElement) -> [String: Any] {
        let frame = item.frame
        return ["identifier": item.identifier, "label": item.label, "title": item.title,
                "selected": item.isSelected, "hittable": item.isHittable,
                "frame": [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]]
    }

    @MainActor
    private func recordAction(_ stage: String, _ method: String, _ output: Evidence) {
        var actions = output.receipt["actions"] as? [[String: Any]] ?? []
        actions.append(["stage": stage, "method": method, "issuedUptime": ProcessInfo.processInfo.systemUptime])
        output.receipt["actions"] = actions
    }

    @MainActor
    private func step(_ name: String, _ output: Evidence) throws {
        output.receipt["currentStep"] = name
        try output.retain()
    }

    @MainActor
    private func wait(_ object: Any, predicate: String, argument: String? = nil, message: String) throws {
        let query = argument.map { NSPredicate(format: predicate, $0) } ?? NSPredicate(format: predicate)
        let expectation = XCTNSPredicateExpectation(predicate: query, object: object)
        try require(XCTWaiter.wait(for: [expectation], timeout: 30) == .completed, message)
    }

    private func absoluteURL(_ value: String?, name: String) throws -> URL {
        guard let value, value.hasPrefix("/"), !value.contains("\0") else {
            throw Failure(message: "The Finder runner must supply an absolute " + name + " path")
        }
        return URL(fileURLWithPath: value).standardizedFileURL
    }

    private func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure(message: message) }
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
