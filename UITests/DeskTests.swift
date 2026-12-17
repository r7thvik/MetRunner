import XCTest

final class DeskTests: XCTestCase {
    @MainActor
    func testTempoModesAndEntry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()
        app.buttons["Add measures"].tap()
        let fixed = app.buttons["Fixed"].firstMatch
        for _ in 0..<4 where !fixed.isHittable { app.swipeUp() }
        XCTAssertTrue(fixed.isHittable)
        XCTAssertFalse(app.sliders["Edit beat"].exists)

        let bpm = app.textFields["BPM"].firstMatch
        bpm.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        bpm.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "180")
        XCTAssertEqual(bpm.value as? String, "180")
        app.buttons["BPM"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Decrease BPM"].waitForExistence(timeout: 5))
        app.buttons["Close"].firstMatch.tap()

        app.buttons["Gradual"].firstMatch.tap()
        XCTAssertTrue(app.sliders["Edit beat"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Start BPM"].exists)
        XCTAssertTrue(app.textFields["End BPM"].exists)
    }

    @MainActor
    func testMeasureDuplicateAndSwipeDeleteUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()

        let undo = app.buttons["Undo measure change"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.isEnabled)
        app.buttons["Measure 3 options"].tap()
        XCTAssertTrue(app.navigationBars["Edit measure"].waitForExistence(timeout: 5))
        app.buttons["Duplicate"].tap()
        let summary = app.staticTexts["21 counts  ·  mm. 1–5"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["measure-4-1"].label.contains("4/4"))
        XCTAssertTrue(app.buttons["measure-5-1"].label.contains("5/4"))
        XCTAssertFalse(undo.isEnabled)

        func swipeMeasure(right: Bool) {
            let row = app.buttons["measure-3-1"]
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: right ? 0.1 : 0.9, dy: 0.5))
            let end = row.coordinate(withNormalizedOffset: CGVector(dx: right ? 0.9 : 0.1, dy: 0.5))
            start.press(
                forDuration: 0, thenDragTo: end,
                withVelocity: .fast, thenHoldForDuration: 0
            )
        }
        swipeMeasure(right: true)
        let question = app.staticTexts["Are you sure you want to delete this measure?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(summary.exists)
        XCTAssertFalse(undo.isEnabled)

        swipeMeasure(right: false)
        XCTAssertTrue(question.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["17 counts  ·  mm. 1–4"].waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.isEnabled)
    }

    @MainActor
    func testDragMeasureAndUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()

        let first = app.buttons["Measure 1 options"]
        let last = app.buttons["measure-4-1"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        first.press(forDuration: 0.7, thenDragTo: last, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertFalse(app.navigationBars["Edit measure"].exists)

        let undo = app.buttons["Undo measure change"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isEnabled, app.debugDescription)
        let moved = app.buttons["measure-3-1"]
        XCTAssertTrue(moved.label.contains("5/4") || app.buttons["measure-4-1"].label.contains("4/4"))
        undo.tap()
        XCTAssertFalse(undo.isEnabled)
        XCTAssertTrue(app.buttons["measure-4-1"].label.contains("5/4"))
    }

    @MainActor
    func testPartPlayback() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), name)
            button.tap()
        }
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        XCTAssertTrue(app.staticTexts["2 parts  ·  5 sets"].waitForExistence(timeout: 5))
        capture("Home")
        tap("Play Set 2 → 3")
        XCTAssertTrue(app.staticTexts["Set 3 → 4"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["End of Part 1"].waitForExistence(timeout: 5))
        capture("Part end")
        tap("Advance to Part 2")
        // The first 7/8 measure lasts 1.25 s. Check before XCTest's first delayed poll.
        let firstBar = app.buttons["Measure 1, jump to beat"]
        XCTAssertTrue(firstBar.exists || firstBar.waitForExistence(timeout: 1))
        XCTAssertTrue(app.staticTexts["Set 4 → 5"].waitForExistence(timeout: 2))
        tap("Stop")
        tap("End of Part 1")
        tap("Continue")
        app.terminate()
        app.launch()
        let preset = app.buttons["End of Part 1"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        XCTAssertEqual(preset.value as? String, "Continue")
        tap("Play Set 2 → 3")
        XCTAssertTrue(app.staticTexts["Set 4 → 5"].waitForExistence(timeout: 8))
        tap("Stop")
    }

    @MainActor
    func testQuickDial() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 4), name)
            button.tap()
        }
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        tap("Quick metronome")
        let dial = app.descendants(matching: .any)["BPM"].firstMatch
        XCTAssertTrue(dial.waitForExistence(timeout: 4))
        XCTAssertEqual(dial.value as? String, "120")
        capture("Dial")
        func point(_ x: CGFloat,_ y: CGFloat) -> XCUICoordinate {
            dial.coordinate(withNormalizedOffset: CGVector(dx:x,dy:y))
        }
        point(0.733,0.196).tap()
        XCTAssertEqual(dial.value as? String, "125")
        tap("Decrease BPM")
        XCTAssertEqual(dial.value as? String, "124")
        tap("Increase BPM")
        XCTAssertEqual(dial.value as? String, "125")
        point(0.8,0.25).press(forDuration: 0.1,thenDragTo: point(0.2,0.25),withVelocity: .slow,thenHoldForDuration: 0.25)
        let selected = Int(dial.value as? String ?? "") ?? 0
        XCTAssertGreaterThan(selected, 125)
        let accents = app.buttons["Accents only"].firstMatch
        XCTAssertEqual(accents.value as? String,"Off")
        accents.tap()
        XCTAssertEqual(accents.value as? String,"On")
        capture("Quick accents")
        tap("Start")
        XCTAssertTrue(app.staticTexts["\(selected)"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["LOOPING · ACCENT"].exists)
        tap("Stop")
        XCTAssertTrue(app.buttons["Accent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["Accent"].value as? String, "Off")
        tap("Quick metronome")
        XCTAssertTrue(accents.waitForExistence(timeout: 3))
        XCTAssertEqual(accents.value as? String,"On")
        accents.tap()
        XCTAssertEqual(accents.value as? String,"Off")
    }

    @MainActor
    func testNewShowAndMeasure() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), name)
            button.tap()
        }
        XCTAssertFalse(app.buttons["Play show"].exists)
        XCTAssertFalse(app.buttons["Range"].exists)
        tap("Play Part 1 measure 4 from beat 1")
        XCTAssertTrue(app.buttons["Measure 4, jump to beat"].waitForExistence(timeout: 3))
        tap("Stop")
        tap("Loop")
        XCTAssertTrue(app.switches["Loop"].waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Loop and range"
        shot.lifetime = .keepAlways
        add(shot)
        tap("Close")
        XCTAssertFalse(app.buttons["New show"].exists)
        tap("Saved shows")
        XCTAssertTrue(app.buttons["SAMPLE"].waitForExistence(timeout: 5))
        tap("New show")
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        let dial = app.descendants(matching: .any)["Initial BPM"].firstMatch
        XCTAssertTrue(dial.waitForExistence(timeout: 3))
        tap("Increase Initial BPM")
        XCTAssertEqual(dial.value as? String, "121")
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Show tempo"
        preview.lifetime = .keepAlways
        add(preview)
        name.tap()
        name.typeText("Exhibition")
        tap("Save")
        XCTAssertTrue(app.buttons["Exhibition"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Part 1"].exists)
        tap("Add part")
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertEqual(name.value as? String, "Part 2")
        tap("Save")
        XCTAssertTrue(app.staticTexts["Part 2"].waitForExistence(timeout: 4))
        app.terminate()
        app.launch()
        tap("Play Part 1 measure 1 from beat 1")
        XCTAssertTrue(app.buttons["Measure 1, jump to beat"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["121"].exists)
        tap("Stop")
        tap("Exhibition")
        tap("SAMPLE")
        XCTAssertTrue(app.buttons["Play Part 1 measure 4 from beat 1"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testClickPatterns() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.exists || button.waitForExistence(timeout: 5), name)
            button.tap()
        }
        func check(_ name: String, _ value: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.exists || button.waitForExistence(timeout: 5), name)
            XCTAssertEqual(button.value as? String, value)
        }
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        tap("measure-4-1")
        check("Beat 1","Accent")
        tap("Beat 1")
        check("Beat 1","Off")
        tap("Beat 3")
        check("Beat 3","Accent")
        capture("Measure clicks")
        tap("All clicks")
        tap("Save")
        tap("Add measures")
        for i in 1...5 { check("Beat \(i)", "Click") }
        tap("Save")
        tap("Accent")
        check("Accent","On")
        capture("Accent override")
        tap("Count-in settings")
        check("Count 1","Accent")
        check("Count 2","Click")
        tap("Count 1")
        tap("Count 3")
        check("Count 1","Off")
        check("Count 3","Accent")
        capture("Count-in clicks")
        tap("Close")
        tap("Accent")
        check("Accent","Off")
        app.terminate()
        app.launch()
        tap("measure-5-1")
        check("Beat 1","Click")
        check("Beat 4","Click")
        tap("Close")
        tap("measure-3-1")
        check("Beat 1","Accent")
        tap("Close")
        tap("Count-in settings")
        check("Count 1","Off")
        check("Count 3","Accent")
    }

    @MainActor
    func testRehearsal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--trial"]
        app.launchEnvironment["MR_TRIAL"] = UUID().uuidString
        app.launch()
        func tap(_ label: String) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.exists || button.waitForExistence(timeout: 6),label)
            button.tap()
        }
        tap("Play Set 1 → 2")
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.buttons["Repeat Rep"].exists)
        tap("Mute")
        tap("Set")
        let board = app.descendants(matching: .any)["Beat display"].firstMatch
        let showingSet = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value ENDSWITH 'of 17'"),object: board)
        XCTAssertEqual(XCTWaiter.wait(for: [showingSet],timeout: 4),.completed)
        tap("Unmute")
        tap("Stop")
        XCTAssertFalse(app.buttons["Repeat Rep"].exists)
        tap("Play Set 1 → 2")
        XCTAssertTrue(app.buttons["Set"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Set"].isSelected)
        tap("Measure")
        tap("Measure 1, jump to beat")
        tap("Play from here")
        tap("Stop")
        tap("Add measures")
        tap("Save")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '22 counts'")).firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '22 counts'")).firstMatch.waitForExistence(timeout: 5))
        tap("Loop")
        tap("Play 56 counts")
        tap("Stop")
        tap("Quick metronome")
        tap("Tap tempo")
        tap("Tap tempo")
        tap("Start")
        tap("Stop")
        tap("Playback settings")
        tap("Test click")
        tap("Close")
        tap("Show options")
        tap("Export show")
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 4) || app.buttons["Copy"].exists || app.staticTexts["Save to Files"].exists)
    }
}
