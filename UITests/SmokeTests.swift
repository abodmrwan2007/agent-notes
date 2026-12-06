import XCTest

/// End-to-end smoke tests on an iPad simulator. Screenshots are written to the host file system
/// (simulator processes can do that) so CI can upload them for a person to inspect: how the app
/// looks is judged from the pictures.
final class SmokeTests: XCTestCase {
    private let shotsDirectory = URL(
        fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? "/tmp/agentnotes-shots",
        isDirectory: true)

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: shotsDirectory, withIntermediateDirectories: true)
    }

    private func launch(language: String, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The simulator has no Apple Pencil, so finger drawing is switched on through the same
        // user default the Settings toggle writes.
        app.launchEnvironment["SHOTS_DIR"] = shotsDirectory.path
        app.launchArguments = [
            "-allowsFingerDrawing", "YES",
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language
        ] + (extraArguments.contains("-whatsNewSeen") ? [] : ["-whatsNewSeen", "99"]) + extraArguments
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: shotsDirectory.appendingPathComponent(name + ".png"))
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Taps the centre of an element by coordinate (SwiftUI rows and menus are not always "hittable").
    private func tap(_ app: XCUIApplication, _ identifier: String, timeout: TimeInterval = 10) {
        let target = element(app, identifier)
        XCTAssertTrue(target.waitForExistence(timeout: timeout), "missing element \(identifier)")
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Opens a SwiftUI Menu button by its label.
    private func openMenu(_ app: XCUIApplication, _ label: String) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "missing menu \(label)")
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
    }

    private func menuItem(_ app: XCUIApplication, _ label: String) {
        let item = app.buttons[label].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "menu item \(label)")
        sleep(1)
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Closes an open popover by tapping outside it.
    private func dismissPopover(_ app: XCUIApplication) {
        let region = app.otherElements["PopoverDismissRegion"].firstMatch
        if region.exists { region.tap() }
        sleep(1)
    }

    private func stroke(_ app: XCUIApplication, from: CGVector, to: CGVector) {
        let start = app.coordinate(withNormalizedOffset: from)
        let end = app.coordinate(withNormalizedOffset: to)
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    /// A point on the current page, as fractions of the page.
    private func onPage(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        element(app, "editor.page").coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Drags across "the start of" in the first paragraph of the fixture PDF's first page.
    private func selectFirstParagraphText(_ app: XCUIApplication) {
        XCTAssertTrue(element(app, "editor.page").waitForExistence(timeout: 5), "page marker")
        onPage(app, 0.024, 0.229).press(forDuration: 0.1, thenDragTo: onPage(app, 0.654, 0.273))
    }

    private func card(_ app: XCUIApplication, titled title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'library.card' AND label CONTAINS %@", title))
            .firstMatch
    }

    private func openNotebook(_ app: XCUIApplication, _ title: String) {
        let notebook = card(app, titled: title)
        XCTAssertTrue(notebook.waitForExistence(timeout: 15), "\(title) missing")
        notebook.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
    }

    private func pressKeys(_ app: XCUIApplication, _ keys: [String]) {
        for key in keys {
            let button = element(app, "key.\(key)")
            XCTAssertTrue(button.waitForExistence(timeout: 5), "calculator key \(key)")
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func addPage(_ app: XCUIApplication, _ template: String) {
        openMenu(app, "Insert")
        menuItem(app, "Add Page")
        menuItem(app, template)
    }

    func test1_createWriteCloseReopenAndRelaunch() {
        var app = launch(language: "en")
        shot("01-library-empty")

        let create = element(app, "library.empty.newNotebook")
        XCTAssertTrue(create.waitForExistence(timeout: 15), "empty-state New Notebook button")
        create.tap()

        let back = element(app, "editor.back")
        XCTAssertTrue(back.waitForExistence(timeout: 15), "editor did not open")
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Undo"].isEnabled, "nothing to undo before writing")
        sleep(2)
        shot("02-editor-empty")

        stroke(app, from: CGVector(dx: 0.40, dy: 0.40), to: CGVector(dx: 0.75, dy: 0.45))
        stroke(app, from: CGVector(dx: 0.45, dy: 0.50), to: CGVector(dx: 0.70, dy: 0.65))
        stroke(app, from: CGVector(dx: 0.70, dy: 0.50), to: CGVector(dx: 0.45, dy: 0.65))
        XCTAssertTrue(app.buttons["Undo"].isEnabled, "strokes were not registered by the canvas")
        shot("03-editor-ink")

        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Redo"].isEnabled)
        shot("04-editor-after-undo")
        app.buttons["Redo"].tap()

        openMenu(app, "Insert")
        shot("04b-insert-menu")
        menuItem(app, "Add Page")
        let grid = app.buttons["Grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "template menu did not open")
        sleep(1)
        grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 5), "second page was not added")
        shot("05-editor-two-pages")

        sleep(2)
        back.tap()
        let card = element(app, "library.card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "notebook card missing in library")
        sleep(2)
        shot("06-library-with-notebook")

        app.terminate()
        app = launch(language: "en")
        let cardAfterRelaunch = element(app, "library.card")
        XCTAssertTrue(cardAfterRelaunch.waitForExistence(timeout: 15), "notebook lost after relaunch")
        cardAfterRelaunch.tap()
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 5), "page count lost after relaunch")
        sleep(2)
        shot("07-reopened-after-relaunch")

        openMenu(app, "Export")
        let exportPDF = app.buttons["PDF with annotations (flattened)"].firstMatch
        XCTAssertTrue(exportPDF.waitForExistence(timeout: 5), "export menu did not open")
        exportPDF.tap()
        XCTAssertTrue(
            app.otherElements["ActivityListView"].waitForExistence(timeout: 20)
                || app.navigationBars["UIActivityContentView"].exists,
            "share sheet did not appear after PDF export")
        sleep(1)
        shot("07b-export-share-sheet")
    }

    func test2_writeThenKillWithoutLeavingEditor() {
        var app = launch(language: "en")
        let card = element(app, "library.card")
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        card.tap()
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))

        stroke(app, from: CGVector(dx: 0.40, dy: 0.75), to: CGVector(dx: 0.75, dy: 0.80))
        sleep(2)
        shot("08-before-kill")
        app.terminate()

        app = launch(language: "en")
        let cardAgain = element(app, "library.card")
        XCTAssertTrue(cardAgain.waitForExistence(timeout: 15))
        cardAgain.tap()
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        shot("09-after-kill-relaunch")
    }

    func test3_arabicInterface() {
        let app = launch(language: "ar")
        XCTAssertTrue(element(app, "library.card").waitForExistence(timeout: 15))
        sleep(2)
        shot("10-library-arabic")
        for _ in 0..<3 where !element(app, "editor.back").exists {
            tap(app, "library.card")
            _ = element(app, "editor.back").waitForExistence(timeout: 10)
        }
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 20))
        sleep(2)
        shot("11-editor-arabic")
        // The pen options in Arabic.
        tap(app, "tool.pen")
        sleep(1)
        shot("11b-pen-options-arabic")
        // Right to left, in landscape.
        dismissPopover(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tap(app, "tool.pen")
        sleep(1)
        shot("11c-pen-options-arabic-landscape")
        dismissPopover(app)
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
    }

    /// Pens and brushes, highlighter, eraser, shapes, favourites, rulers, calculator, timer and
    /// the toolbar customizer.
    func test4_editorTools() {
        continueAfterFailure = true
        let app = launch(language: "en")
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)

        // The pen is already chosen: a second tap opens its options.
        tap(app, "tool.pen")
        XCTAssertTrue(app.buttons["Rainbow Pen"].firstMatch.waitForExistence(timeout: 5), "pen options did not open")
        sleep(1)
        shot("12-pen-options")
        app.buttons["Rainbow Pen"].firstMatch.tap()
        tap(app, "pen.favorite")
        let advanced = app.buttons["Advanced"].firstMatch
        XCTAssertTrue(advanced.waitForExistence(timeout: 5), "Advanced tab missing")
        advanced.tap()
        sleep(1)
        shot("13-pen-advanced")
        dismissPopover(app)
        stroke(app, from: CGVector(dx: 0.30, dy: 0.40), to: CGVector(dx: 0.70, dy: 0.45))
        sleep(1)
        XCTAssertTrue(element(app, "favorite.pen").exists, "favourite pen missing")

        // More pens, each drawn once.
        for (pen, y) in [("Dashed Pen", 0.50), ("Neon Pen", 0.55), ("Double-line Pen", 0.60), ("Glitter Pen", 0.65)] {
            tap(app, "tool.pen")
            let item = app.buttons[pen].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "\(pen) missing")
            item.tap()
            dismissPopover(app)
            stroke(app, from: CGVector(dx: 0.30, dy: y), to: CGVector(dx: 0.70, dy: y + 0.03))
        }
        tap(app, "tool.highlighter")
        stroke(app, from: CGVector(dx: 0.30, dy: 0.72), to: CGVector(dx: 0.70, dy: 0.72))
        tap(app, "tool.shapes")
        stroke(app, from: CGVector(dx: 0.30, dy: 0.80), to: CGVector(dx: 0.70, dy: 0.86))
        sleep(1)
        shot("14-pens-on-page")

        tap(app, "tool.highlighter")
        tap(app, "tool.highlighter")
        sleep(1)
        shot("15-highlighter-options")
        dismissPopover(app)
        tap(app, "tool.eraser")
        tap(app, "tool.eraser")
        sleep(1)
        shot("16-eraser-options")
        dismissPopover(app)

        // Rulers.
        tap(app, "tool.ruler")
        for (guide, file) in [("ruler", "17-ruler"), ("circle", "17b-circle"), ("setSquare", "17c-set-square"), ("protractor", "17d-protractor")] {
            tap(app, "guide.choice.\(guide)")
            sleep(1)
            XCTAssertTrue(element(app, "guide.\(guide)").exists, "\(guide) not shown")
            shot(file)
        }
        app.buttons["Clear"].firstMatch.tap()
        sleep(1)
        shot("17e-clear-protractor")
        app.buttons["Hide Ruler"].firstMatch.tap()
        dismissPopover(app)

        // Calculator.
        let input = element(app, "calculator.input")
        for _ in 0..<3 where !input.exists {
            tap(app, "rail.calculator")
            _ = input.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(input.exists, "calculator missing")
        pressKeys(app, ["2", "+", "3", "×", "4", "="])
        XCTAssertEqual(input.value as? String, "14")
        pressKeys(app, ["AC", "sin", "3", "0", ")", "="])
        XCTAssertEqual(input.value as? String, "0.5")
        sleep(1)
        shot("18-calculator")
        tap(app, "calculator.insert")
        app.buttons["Handwriting"].firstMatch.tap()
        let pad = element(app, "handwriting.pad")
        XCTAssertTrue(pad.waitForExistence(timeout: 5), "handwriting pad")
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2))
            .press(forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)))
        sleep(1)
        shot("19-handwriting-calculator")
        tap(app, "calculator.close")

        // Timer: it counts down, and keeps showing on the page.
        tap(app, "rail.timer")
        tap(app, "timer.start")
        let remaining = element(app, "timer.remaining")
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        sleep(3)
        XCTAssertNotEqual(remaining.label, "05:30", "timer did not count down")
        shot("20-timer")
        dismissPopover(app)
        XCTAssertTrue(element(app, "timer.pill").waitForExistence(timeout: 5), "timer pill missing")

        // Customize the toolbar.
        tap(app, "toolbar.customize")
        XCTAssertTrue(element(app, "customize.done").waitForExistence(timeout: 5))
        sleep(1)
        shot("21-customize-toolbar")
        tap(app, "customize.done")
    }

    /// What the last stroke did, reported by the editor in Debug builds.
    private func inkProbe(_ app: XCUIApplication) -> String {
        let probe = element(app, "editor.inkProbe")
        return probe.exists ? probe.label : "missing"
    }

    private func choosePen(_ app: XCUIApplication, _ name: String) {
        // Not the saved favourite with the same name on the edge of the page.
        let card = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'favorite.pen'", name)).firstMatch
        tap(app, "tool.pen")
        if !card.waitForExistence(timeout: 3) {
            tap(app, "tool.pen")
        }
        let item = card
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(name) missing")
        item.tap()
        dismissPopover(app)
    }

    /// Live effect ink, hold-to-correct while the pen is down, dots, and one-step undo.
    /// The simulator draws with a finger; what Apple Pencil pressure and tilt look like is checked on a device.
    func test4b_liveInkAndHoldToShape() {
        continueAfterFailure = true
        let app = launch(language: "en")
        tap(app, "library.new", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)

        // Neon: drawn by the live engine while the finger moves; the saved strokes are the preview's.
        choosePen(app, "Neon Pen")
        stroke(app, from: CGVector(dx: 0.30, dy: 0.30), to: CGVector(dx: 0.75, dy: 0.34))
        sleep(1)
        var probe = inkProbe(app)
        XCTAssertTrue(probe.hasPrefix("effect neon"), "neon stroke not drawn live: \(probe)")
        XCTAssertTrue(probe.contains("match yes"), "saved neon differs from the preview: \(probe)")
        shot("22a-neon-live")
        // One neon stroke is one undo step (it is four PencilKit strokes).
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        app.buttons["Undo"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["Undo"].isEnabled, "neon stroke needed more than one undo")
        app.buttons["Redo"].tap()
        sleep(1)
        XCTAssertTrue(app.buttons["Undo"].isEnabled)

        // Rainbow, glitter, dashed and double-line, each live.
        for (pen, key, y) in [("Rainbow Pen", "rainbow", 0.40), ("Glitter Pen", "glitter", 0.46),
                              ("Dashed Pen", "dashed", 0.52), ("Double-line Pen", "doubleLine", 0.58)] {
            choosePen(app, pen)
            stroke(app, from: CGVector(dx: 0.30, dy: y), to: CGVector(dx: 0.75, dy: y + 0.03))
            sleep(1)
            probe = inkProbe(app)
            XCTAssertTrue(probe.hasPrefix("effect \(key)") && probe.contains("match yes"), "\(pen): \(probe)")
        }
        // A tap with an effect pen leaves a dot (the dots of "تثبيت").
        choosePen(app, "Dotted Pen")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.66)).tap()
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("effect dotted"), "tap left no dot: \(inkProbe(app))")
        shot("22b-effects-live")

        // Hold-to-correct with a normal pen: drag, keep the finger down 1.6 s, lift.
        choosePen(app, "Ballpoint")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.74))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.80)),
                    withVelocity: .slow, thenHoldForDuration: 1.6)
        sleep(1)
        probe = inkProbe(app)
        XCTAssertTrue(probe.hasPrefix("shape line shownWhileDown yes"), "shape not corrected while held: \(probe)")
        // Lifting after half a second keeps the hand-drawn stroke.
        let second = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.84))
        second.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.88)),
                     withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
        probe = inkProbe(app)
        XCTAssertTrue(probe.hasPrefix("pencilkit freehand"), "short hold was corrected: \(probe)")
        shot("22c-hold-to-shape")
    }

    /// With "hold to draw shapes" off, holding the pen keeps the hand-drawn stroke.
    func test4c_holdToShapeOff() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-snapShapesOnHold", "NO"])
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.66)),
                    withVelocity: .slow, thenHoldForDuration: 1.6)
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("pencilkit freehand"), "corrected although the option is off: \(inkProbe(app))")
        // The pen panel in landscape.
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        tap(app, "tool.pen")
        sleep(1)
        shot("22d-pen-panel-landscape")
        dismissPopover(app)
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
    }

    /// The hold time is a setting: with 0.5 s, holding 0.8 s already corrects the shape.
    func test4d_shorterHoldTime() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-shapeHoldDuration", "0.5"])
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.66)),
                    withVelocity: .slow, thenHoldForDuration: 0.8)
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("shape line"), "0.5 s hold time not used: \(inkProbe(app))")
    }

    /// Handwriting to text: after a pause the written strokes become a text box; Undo brings them
    /// back. The text itself comes from a fixed Debug answer (the simulator cannot handwrite).
    func test4e_handwritingToText() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: [
            "-inkToText.enabled", "YES", "-inkToText.delay", "0.8", "-beautify.mode", "font",
            "-beautify.latin", "shadowsintolight", "-uiTestInkToTextMock", "6one B12 Anatomy 3 تثبيت"
        ])
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        stroke(app, from: CGVector(dx: 0.30, dy: 0.40), to: CGVector(dx: 0.45, dy: 0.42))
        stroke(app, from: CGVector(dx: 0.47, dy: 0.40), to: CGVector(dx: 0.60, dy: 0.43))
        sleep(4)
        // "6one" is read as "bone"; "B12" stays as written.
        // (The second stroke may be read after the first and then joins its line.)
        let converted = inkProbe(app)
        XCTAssertTrue(converted.hasPrefix("inkToText") && converted.contains("bone B12 Anatomy 3"),
                      "handwriting was not converted: \(converted)")
        shot("22e-handwriting-to-text")
        app.buttons["Undo"].tap()
        sleep(1)
        shot("22f-handwriting-back-after-undo")
        app.buttons["Redo"].tap()
        sleep(1)
        // The eraser takes the beautified text away like ink; Undo brings it back.
        tap(app, "tool.eraser")
        sleep(1)
        stroke(app, from: CGVector(dx: 0.25, dy: 0.41), to: CGVector(dx: 0.70, dy: 0.42))
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("eraser removed"), "eraser left the text: \(inkProbe(app))")
        app.buttons["Undo"].tap()
        sleep(1)
        // Writing on the beautified line goes into it instead of making a new box.
        choosePen(app, "Ballpoint")
        stroke(app, from: CGVector(dx: 0.38, dy: 0.405), to: CGVector(dx: 0.42, dy: 0.415))
        sleep(4)
        XCTAssertTrue(inkProbe(app).hasPrefix("inkToText inserted"), "not written into the line: \(inkProbe(app))")
        shot("22e2-written-into-line")
        // The beautification settings with a preview of the fonts.
        tap(app, "rail.settings")
        XCTAssertTrue(element(app, "beautify.preview").waitForExistence(timeout: 5), "beautification settings missing")
        sleep(1)
        shot("22g-beautification-settings")
        // Choosing an Arabic font from the gallery of previews.
        let marhey = element(app, "beautify.font.marhey")
        if marhey.waitForExistence(timeout: 3) {
            marhey.tap()
            sleep(1)
            shot("22h-font-gallery-marhey")
        } else {
            XCTFail("font gallery missing")
        }
        app.buttons["Done"].firstMatch.tap()
        sleep(1)

        // The translate tool draws a dashed outline, not ink.
        tap(app, "tool.lookup")
        onPage(app, 0.2, 0.2).press(forDuration: 0.05, thenDragTo: onPage(app, 0.5, 0.3))
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("lookup outline"), "translate did not use the outline: \(inkProbe(app))")
    }

    /// "Refine my handwriting" (the default): after a pause the strokes just written stay the
    /// writer's own but are straightened onto the ruled line; Undo brings back the sloped writing.
    func test4f_refineHandwriting() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-inkToText.enabled", "YES", "-inkToText.delay", "2.5"])
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        // Three "words" written going uphill.
        stroke(app, from: CGVector(dx: 0.25, dy: 0.50), to: CGVector(dx: 0.38, dy: 0.48))
        stroke(app, from: CGVector(dx: 0.40, dy: 0.475), to: CGVector(dx: 0.55, dy: 0.455))
        stroke(app, from: CGVector(dx: 0.57, dy: 0.45), to: CGVector(dx: 0.72, dy: 0.43))
        shot("22i-refine-before")
        sleep(5)
        let probe = inkProbe(app)
        XCTAssertTrue(probe.hasPrefix("refine 3 strokes"), "handwriting was not refined: \(probe)")
        let moved = Int(probe.components(separatedBy: "moved ").last?.split(separator: " ").first ?? "") ?? 0
        XCTAssertGreaterThan(moved, 3, "the strokes did not move: \(probe)")
        shot("22j-refine-after")
        app.buttons["Undo"].tap()
        sleep(1)
        shot("22k-refine-undo")
    }

    /// Lasso: beautified text and ink are selected together; move, resize, duplicate, copy and
    /// paste, delete. Also the colour themes of the pen panel.
    func test4h_lassoSelection() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: [
            "-inkToText.enabled", "YES", "-inkToText.delay", "0.8", "-beautify.mode", "font",
            "-uiTestInkToTextMock", "Lasso me"
        ])
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        // Handwriting that becomes a beautified text box…
        choosePen(app, "Ballpoint")
        stroke(app, from: CGVector(dx: 0.30, dy: 0.30), to: CGVector(dx: 0.52, dy: 0.31))
        sleep(3)
        XCTAssertTrue(inkProbe(app).hasPrefix("inkToText Lasso me"), "no text box: \(inkProbe(app))")
        // …and ink (tape is never converted).
        choosePen(app, "Tape")
        stroke(app, from: CGVector(dx: 0.30, dy: 0.37), to: CGVector(dx: 0.52, dy: 0.37))
        sleep(1)

        // A straight drag with the lasso selects the rectangle it spans.
        tap(app, "tool.lasso")
        sleep(1)
        stroke(app, from: CGVector(dx: 0.22, dy: 0.25), to: CGVector(dx: 0.70, dy: 0.43))
        sleep(1)
        // (The test notebook also has ink from earlier tests in this area.)
        let lassoProbe = inkProbe(app)
        XCTAssertTrue(lassoProbe.hasPrefix("lasso selected") && !lassoProbe.contains(" 0 strokes") && !lassoProbe.contains(" 0 objects"),
                      "lasso: \(lassoProbe)")
        XCTAssertTrue(element(app, "selection.copy").waitForExistence(timeout: 3), "selection menu missing")
        shot("23a-lasso-selected")

        // Move: drag from the middle of the selection.
        var box = element(app, "selection.box").frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: box.midX, dy: box.midY))
            .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: box.midX + 40, dy: box.midY + 60)))
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("selection moved"), "move: \(inkProbe(app))")
        // Resize: pull the top-left corner out (it stays on screen).
        box = element(app, "selection.box").frame
        origin.withOffset(CGVector(dx: box.minX + 2, dy: box.minY + 2))
            .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: box.minX - 80, dy: box.minY - 40)))
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("selection resized"), "resize: \(inkProbe(app))")
        shot("23b-lasso-moved-resized")

        tap(app, "selection.duplicate")
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("selection pasted"), "duplicate: \(inkProbe(app))")
        tap(app, "selection.copy")
        sleep(1)
        // A tap on an empty part of the page offers Paste.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.85)).tap()
        sleep(1)
        tap(app, "selection.paste", timeout: 3)
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("selection pasted"), "paste: \(inkProbe(app))")
        shot("23c-lasso-pasted")
        tap(app, "selection.delete")
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("selection deleted"), "delete: \(inkProbe(app))")

        // Colour themes in the pen panel.
        tap(app, "tool.pen")
        if !element(app, "color.theme.galaxy").waitForExistence(timeout: 3) { tap(app, "tool.pen") }
        if element(app, "color.theme.galaxy").waitForExistence(timeout: 3) {
            tap(app, "color.theme.galaxy")
            sleep(1)
            shot("23d-colour-themes")
        } else {
            XCTFail("colour themes missing")
        }
        dismissPopover(app)
    }

    /// Cover tape: the Tape pen covers writing; a finger tap reveals it, another tap covers it.
    func test4g_coverTape() {
        continueAfterFailure = true
        let app = launch(language: "en")
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        choosePen(app, "Ballpoint")
        stroke(app, from: CGVector(dx: 0.32, dy: 0.55), to: CGVector(dx: 0.62, dy: 0.57))
        choosePen(app, "Tape")
        stroke(app, from: CGVector(dx: 0.28, dy: 0.56), to: CGVector(dx: 0.66, dy: 0.56))
        sleep(1)
        shot("22l-tape-covered")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.56)).tap()
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("tape revealed"), "tape not revealed: \(inkProbe(app))")
        shot("22m-tape-revealed")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.56)).tap()
        sleep(1)
        XCTAssertTrue(inkProbe(app).hasPrefix("tape covered"), "tape not covered again: \(inkProbe(app))")
    }

    func test5_pageObjects() {
        var app = launch(language: "en")
        tap(app, "library.card", timeout: 15)
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(1)

        openMenu(app, "Insert")
        menuItem(app, "Shape")
        menuItem(app, "Rectangle")
        XCTAssertTrue(element(app, "object.delete").waitForExistence(timeout: 5), "shape was not inserted and selected")
        shot("22-object-shape")

        let centre = CGVector(dx: 0.57, dy: 0.55)
        app.coordinate(withNormalizedOffset: centre)
            .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.30)))
        shot("23-object-moved")

        openMenu(app, "Insert")
        menuItem(app, "Sticky Note")
        menuItem(app, "Plain")
        let editor = element(app, "object.textEditor")
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "text sheet did not open")
        editor.tap()
        editor.typeText("Mitral valve = الصمام التاجي")
        app.buttons["Done"].tap()
        XCTAssertTrue(element(app, "object.editText").waitForExistence(timeout: 5), "sticky note not selected")
        sleep(1)
        shot("24-object-sticky")

        tap(app, "object.rotate")
        tap(app, "object.duplicate")
        sleep(1)
        shot("25-object-rotated-duplicated")
        app.buttons["Undo"].tap()
        sleep(1)

        // The text tool adds text boxes.
        tap(app, "objects.addText")
        sleep(1)
        shot("26-text-box")

        sleep(1)
        app.terminate()
        app = launch(language: "en")
        XCTAssertTrue(element(app, "library.card").waitForExistence(timeout: 15))
        sleep(2)
        shot("27-library-cover-with-objects")
        tap(app, "library.card")
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        shot("28-objects-after-relaunch")
    }

    private func search(_ app: XCUIApplication, _ text: String) {
        let field = element(app, "search.field")
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field")
        field.tap()
        if let current = field.value as? String, !current.isEmpty, current != "Search all notes" {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText(text)
    }

    func test6_pdfSearchTranslateAndSelection() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-uiTestSeedPDF", "-uiTestNoTranslation"])
        tap(app, "sidebar.search", timeout: 15)

        search(app, "mitral valve")
        XCTAssertTrue(element(app, "search.hit").waitForExistence(timeout: 20), "no result for 'mitral valve'")
        sleep(1)
        shot("29-search-results")

        search(app, "الصمام التاجي")
        let arabicHit = element(app, "search.hit").waitForExistence(timeout: 10)
        sleep(1)
        shot("30-search-arabic")
        XCTAssertTrue(arabicHit, "no result for the Arabic query")

        search(app, "mitral valve")
        XCTAssertTrue(element(app, "search.hit").waitForExistence(timeout: 10))
        tap(app, "search.hit")
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15), "result did not open the PDF")
        sleep(2)
        shot("31-result-opened-highlighted")

        app.buttons["Select Text"].firstMatch.tap()
        selectFirstParagraphText(app)
        XCTAssertTrue(element(app, "text.copy").waitForExistence(timeout: 5), "no text was selected")
        sleep(1)
        shot("32-text-selected")

        // Translate tool: drag across the heading; the translation appears beside it.
        tap(app, "tool.lookup")
        sleep(1)
        onPage(app, 0.09, 0.056).press(forDuration: 0.05, thenDragTo: onPage(app, 0.56, 0.114))
        XCTAssertTrue(element(app, "translate.bubble").waitForExistence(timeout: 20), "translation did not appear")
        sleep(3)
        shot("32b-translate-bubble")
        if element(app, "translate.close").exists { tap(app, "translate.close") }
        tap(app, "tool.lookup")
        sleep(1)
        shot("32c-translate-options")
        dismissPopover(app)

        // Search inside the notebook.
        tap(app, "rail.search")
        let field = element(app, "docsearch.field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("systole\n")
        XCTAssertTrue(element(app, "docsearch.hit").waitForExistence(timeout: 10), "no hit in this notebook")
        sleep(1)
        shot("33-notebook-search")
        tap(app, "docsearch.hit")

        // Bookmark and contents.
        tap(app, "rail.bookmarks")
        tap(app, "bookmark.toggle")
        sleep(1)
        shot("34-bookmarks")
        dismissPopover(app)
        tap(app, "rail.contents")
        sleep(1)
        shot("34b-contents")
        dismissPopover(app)

        // "Where else?" goes back to search with the selected text.
        app.buttons["Select Text"].firstMatch.tap()
        selectFirstParagraphText(app)
        if element(app, "text.searchNotes").waitForExistence(timeout: 5) {
            tap(app, "text.searchNotes")
            XCTAssertTrue(element(app, "search.hit").waitForExistence(timeout: 15), "where-else search found nothing")
            sleep(1)
            shot("35-where-else")
        }

        if !element(app, "search.field").exists { tap(app, "sidebar.search") }
        search(app, "aortic valve")
        XCTAssertTrue(element(app, "search.hit").waitForExistence(timeout: 10), "no result on the rotated page")
        tap(app, "search.hit")
        XCTAssertTrue(element(app, "editor.back").waitForExistence(timeout: 15))
        sleep(2)
        shot("36-rotated-page-highlight")
    }

    func test7_tagsImagesAndShapeSnapping() {
        continueAfterFailure = true
        var app = launch(language: "en", extraArguments: ["-uiTestSeedPDF"])

        openNotebook(app, "Whiteboard photos")
        let pageCount = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'of 2'")).firstMatch
        XCTAssertTrue(pageCount.waitForExistence(timeout: 5), "expected two image pages")
        shot("37-image-pages")

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.62))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.70))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.9)
        sleep(1)
        shot("38-stroke-held-snapped")
        XCTAssertTrue(app.buttons["Undo"].isEnabled, "the stroke was not registered")
        app.buttons["Undo"].tap()
        tap(app, "editor.back")

        let cardiology = card(app, titled: "Cardiology fixture")
        XCTAssertTrue(cardiology.waitForExistence(timeout: 10))
        cardiology.press(forDuration: 1.2)
        let tagsItem = app.buttons["Tags…"].firstMatch
        XCTAssertTrue(tagsItem.waitForExistence(timeout: 5), "Tags… menu item")
        tagsItem.tap()
        let field = element(app, "tags.newTag")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("cardiology\n")
        tap(app, "tags.done")
        sleep(1)
        shot("39-card-with-tag")

        app.terminate()
        app = launch(language: "en")
        let tagRow = app.staticTexts["cardiology"].firstMatch
        XCTAssertTrue(tagRow.waitForExistence(timeout: 15), "tag missing from the sidebar after relaunch")
        tagRow.tap()
        sleep(1)
        XCTAssertTrue(card(app, titled: "Cardiology fixture").exists, "tag filter does not show the tagged notebook")
        XCTAssertFalse(card(app, titled: "Whiteboard photos").exists, "tag filter shows an untagged notebook")
        shot("40-tag-filter")
    }

    func test8_plannerAndStickers() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-uiTestSeedPDF"])
        openNotebook(app, "Untitled notebook")
        addPage(app, "Planner")
        sleep(2)
        shot("41-planner-page")

        // The sticker tool in the bar.
        tap(app, "tool.stickers")
        XCTAssertTrue(element(app, "sticker.tw-1fac0").waitForExistence(timeout: 5), "sticker picker did not open")
        sleep(1)
        shot("42-sticker-tool")
        tap(app, "sticker.tw-1fac0")
        XCTAssertTrue(element(app, "object.delete").waitForExistence(timeout: 5), "sticker was not inserted")
        openMenu(app, "Insert")
        menuItem(app, "Sticker…")
        tap(app, "sticker.tw-1fac1")
        sleep(1)
        shot("43-stickers-on-page")
    }

    func test9_laserPenAndReadingMode() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-uiTestSeedPDF"])
        openNotebook(app, "Untitled notebook")

        tap(app, "tool.laser")
        stroke(app, from: CGVector(dx: 0.35, dy: 0.50), to: CGVector(dx: 0.70, dy: 0.55))
        shot("44-laser-pen")
        sleep(3)
        shot("45-laser-gone")

        tap(app, "editor.reading")
        sleep(1)
        XCTAssertFalse(app.buttons["Undo"].exists, "toolbar still visible in reading mode")
        tap(app, "editor.laser")
        let area = element(app, "editor.laserArea")
        XCTAssertTrue(area.waitForExistence(timeout: 5), "laser overlay")
        area.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: area.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        shot("46-reading-mode-laser")
        tap(app, "editor.reading")
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5), "tools did not come back after reading mode")
    }

    // Named "9z" so it runs after test9 (XCTest runs tests in alphabetical order).
    func test9z_coversLockAppearance() {
        continueAfterFailure = true
        var app = launch(language: "en", extraArguments: ["-uiTestSeedPDF"])

        let notebook = card(app, titled: "Whiteboard photos")
        XCTAssertTrue(notebook.waitForExistence(timeout: 15))
        notebook.press(forDuration: 1.2)
        let coverMenu = app.buttons["Cover"].firstMatch
        XCTAssertTrue(coverMenu.waitForExistence(timeout: 5), "Cover menu")
        coverMenu.tap()
        XCTAssertTrue(app.buttons["Choose Photo…"].firstMatch.waitForExistence(timeout: 5), "photo cover missing")
        let coral = app.buttons["Coral"].firstMatch
        XCTAssertTrue(coral.waitForExistence(timeout: 5))
        coral.tap()
        sleep(1)
        shot("50-coral-cover")

        notebook.press(forDuration: 1.2)
        let lock = app.buttons["Lock…"].firstMatch
        XCTAssertTrue(lock.waitForExistence(timeout: 5), "Lock menu item")
        lock.tap()
        sleep(3)
        shot("51-lock-asks-for-passcode")

        app.terminate()
        app = launch(language: "en")
        let again = card(app, titled: "Whiteboard photos")
        XCTAssertTrue(again.waitForExistence(timeout: 15))
        XCTAssertFalse(again.label.contains("Locked"), "the notebook was locked without authentication")

        // Dark mode from the sidebar.
        tap(app, "sidebar.darkMode")
        sleep(2)
        shot("52-library-dark")
        tap(app, "sidebar.darkMode")
        sleep(1)

        app.staticTexts["Settings"].firstMatch.tap()
        let picker = element(app, "settings.interfaceColor")
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        sleep(1)
        shot("53-settings")
    }

    func test9zz_whatsNewStickyNotesAndFolders() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-whatsNewSeen", "0"])
        let done = element(app, "whatsNew.done")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "What's New did not open")
        sleep(1)
        shot("54-whats-new")
        tap(app, "whatsNew.done")

        openNotebook(app, "Untitled notebook")
        for style in ["Lined", "Taped", "Pinned"] {
            openMenu(app, "Insert")
            menuItem(app, "Sticky Note")
            menuItem(app, style)
            let editor = element(app, "object.textEditor")
            if editor.waitForExistence(timeout: 5) {
                editor.tap()
                editor.typeText(style == "Lined" ? "Left ventricle" : "البطين الأيسر")
                app.buttons["Done"].firstMatch.tap()
            }
        }
        sleep(1)
        shot("55-sticky-styles")
        tap(app, "editor.back")

        // A folder shows as a coloured card in the library.
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        menuItem(app, "New Folder")
        let nameField = app.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.typeText("Anatomy")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(element(app, "library.folder").waitForExistence(timeout: 5), "folder card missing")
        sleep(1)
        shot("56-library-folder")
    }

    func test9zzz_lectureRecording() {
        continueAfterFailure = true
        addUIInterruptionMonitor(withDescription: "Microphone") { alert in
            for label in ["Allow", "OK"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
        let app = launch(language: "en")
        openNotebook(app, "Untitled notebook")

        tap(app, "editor.record")
        sleep(3)
        shot("57-recording")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.90))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.70, dy: 0.92)))
        sleep(8)
        tap(app, "editor.record")
        sleep(1)

        tap(app, "rail.recordings")
        XCTAssertTrue(element(app, "audio.recording").waitForExistence(timeout: 5), "no recording saved")
        shot("58-recordings-list")
        let listen = app.switches["audio.listen"].firstMatch
        XCTAssertTrue(listen.waitForExistence(timeout: 5), "listen switch")
        for _ in 0..<3 where (listen.value as? String) != "1" {
            listen.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            sleep(1)
        }
        XCTAssertEqual(listen.value as? String, "1", "listening mode did not turn on")
        dismissPopover(app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.91)).tap()
        shot("58b-after-tapping-writing")
        tap(app, "rail.recordings")
        XCTAssertTrue(app.progressIndicators.firstMatch.waitForExistence(timeout: 5), "tapping the writing did not play the recording")
        sleep(1)
        shot("59-tap-writing-plays-audio")
    }

    /// Text recognition on a PDF page, text tools (look up), new papers and export as images.
    func test9zzzz_textToolsPapersExport() {
        continueAfterFailure = true
        let app = launch(language: "en", extraArguments: ["-uiTestSeedPDF"])
        openNotebook(app, "Cardiology fixture")

        openMenu(app, "Page actions")
        let recognize = app.buttons["Recognize All Text on Page"].firstMatch
        XCTAssertTrue(recognize.waitForExistence(timeout: 5), "page actions menu")
        recognize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let text = element(app, "textTools.text")
        XCTAssertTrue(text.waitForExistence(timeout: 30), "no recognized text sheet")
        sleep(1)
        shot("90-recognized-text")
        XCTAssertTrue((text.value as? String ?? "").localizedCaseInsensitiveContains("cardiology"), "lecture title not recognized")
        tap(app, "textTools.insert")
        sleep(1)

        for _ in 0..<3 where !element(app, "text.tools").exists {
            app.buttons["Select Text"].firstMatch.tap()
            sleep(1)
            selectFirstParagraphText(app)
            _ = element(app, "text.tools").waitForExistence(timeout: 5)
        }
        tap(app, "text.tools")
        XCTAssertTrue(element(app, "textTools.speak").waitForExistence(timeout: 5), "text tools sheet")
        sleep(1)
        shot("93-text-tools")
        tap(app, "textTools.done")

        for (template, name) in [("Music Staff", "94-music-staff"), ("Checklist", "95-checklist"), ("Isometric Dots", "96-isometric")] {
            addPage(app, template)
            sleep(2)
            shot(name)
        }

        openMenu(app, "Export")
        let images = app.buttons["Pages as Images (PNG)"].firstMatch
        XCTAssertTrue(images.waitForExistence(timeout: 5))
        images.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(4)
        shot("97-export-images")
    }

    /// Flashcard deck and review session, a page link, and version history.
    func test9zzzzz_flashcardsLinksHistory() {
        continueAfterFailure = true
        let app = launch(language: "en")

        let flashcards = app.buttons["Flashcards"].firstMatch
        XCTAssertTrue(flashcards.waitForExistence(timeout: 15), "Flashcards switch missing")
        flashcards.tap()
        tap(app, "deck.new")
        let nameField = app.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.typeText("Cardiology")
        app.buttons["Save"].firstMatch.tap()
        tap(app, "deck.row")
        tap(app, "deck.addCard")
        let front = element(app, "card.front")
        XCTAssertTrue(front.waitForExistence(timeout: 5))
        front.tap()
        front.typeText("Pacemaker of the heart")
        let back = element(app, "card.back")
        back.tap()
        back.typeText("Sinoatrial node")
        tap(app, "card.save")
        sleep(1)
        shot("100-deck")
        tap(app, "deck.study")
        tap(app, "session.card")
        sleep(1)
        shot("101-card-answer")
        tap(app, "session.remembered")
        XCTAssertTrue(element(app, "session.done").waitForExistence(timeout: 5), "session did not finish")
        tap(app, "session.close")

        // Switching sidebar sections resets the library to its notes.
        app.staticTexts["Recents"].firstMatch.tap()
        sleep(1)
        app.staticTexts["Home"].firstMatch.tap()
        sleep(1)
        openNotebook(app, "Untitled notebook")
        openMenu(app, "Insert")
        menuItem(app, "Link…")
        tap(app, "link.add")
        sleep(1)
        shot("103-link-on-page")
        tap(app, "object.openLink")
        sleep(2)
        shot("104-link-opened")

        tap(app, "editor.back")
        sleep(3)
        let again = card(app, titled: "Untitled notebook")
        XCTAssertTrue(again.waitForExistence(timeout: 15))
        again.press(forDuration: 1.2)
        let history = app.buttons["Version History…"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5), "version history menu item")
        history.tap()
        XCTAssertTrue(element(app, "history.restore").waitForExistence(timeout: 5), "no saved version")
        sleep(1)
        shot("105-version-history")
    }
}
