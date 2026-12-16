//
//  CameraUITests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import XCTest

/// Runs in the simulator, where a still frame replaces the camera.
final class CameraUITests: XCTestCase {
    private var app: XCUIApplication!

    @MainActor
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["SKIP_INTRO"] = "1"
        app.launchEnvironment["DISABLE_TIPS"] = "1"
        app.launchEnvironment["SKIP_LEFTOVERS"] = "1"
        app.launchEnvironment["SIMULATED_PRO"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 20))
    }

    @MainActor
    func testTapTurnsEffectOnAndOff() {
        let hearts = app.buttons["Glass Hearts"], snow = app.buttons["Snow Globe"]
        hearts.tap()
        snow.tap()
        expect(hearts, selected: true)
        expect(snow, selected: true)
        hearts.tap()
        expect(hearts, selected: false)
        expect(snow, selected: true)
    }

    @MainActor
    private func expect(_ element: XCUIElement, selected: Bool, line: UInt = #line) {
        XCTAssertTrue(element.wait(for: \.isSelected, toEqual: selected, timeout: 5), line: line)
    }

    @MainActor
    private func keepScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A tap on a sheet that is still sliding in is lost.
    @MainActor
    private func waitUntilStill(_ element: XCUIElement) {
        var last = CGRect.null
        for _ in 0..<20 where element.frame != last {
            last = element.frame
            RunLoop.current.run(until: .now + 0.2)
        }
    }

    @MainActor
    func testLongPressOffersThreeLooks() {
        let hearts = app.buttons["Glass Hearts"]
        hearts.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Look 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Look 3"].exists)
        app.buttons["Look 2"].tap()
        XCTAssertTrue(app.buttons["Look 2"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(hearts.isSelected)
    }

    @MainActor
    func testTapRecordsUntilNextTap() {
        app.buttons["Record"].tap()
        let stop = app.buttons["Stop recording"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Switch camera"].exists)
        stop.tap()
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Save"].exists)
    }

    @MainActor
    func testHoldRecordsUntilRelease() {
        app.buttons["Record"].press(forDuration: 2)
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testRetakeReturnsToTheCamera() {
        app.buttons["Record"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["Retake"].waitForExistence(timeout: 15))
        app.buttons["Retake"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 5))
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testExportSettingsChangeTheSizeAndShare() {
        app.buttons["Record"].press(forDuration: 2)
        XCTAssertTrue(app.buttons["Export"].waitForExistence(timeout: 15))
        keepScreenshot("result")
        app.buttons["Export"].tap()
        let size = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'About'")).firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 5))
        waitUntilStill(size)
        let original = size.label
        app.buttons["30"].tap()
        app.buttons["720p"].tap()
        app.buttons["Small"].tap()
        XCTAssertTrue(app.buttons["Small"].isSelected)
        XCTAssertNotEqual(size.label, original)
        keepScreenshot("export")
        app.buttons.matching(identifier: "Share").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 30))
    }

    @MainActor
    private func launch(previous: String) {
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "SKIP_INTRO")
        app.launchEnvironment["SIMULATED_VERSION"] = previous
        app.launch()
    }

    @MainActor
    func testOnboardingLeadsToTheCamera() {
        launch(previous: "")
        for title in ["Effects all around you", "Tap to turn on, hold to choose", "Make it yours"] {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10))
            waitUntilStill(app.staticTexts[title])
            keepScreenshot("intro_\(title.prefix(4))")
            app.buttons["Next"].tap()
        }
        XCTAssertTrue(app.staticTexts["Send a feeling"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testSkipGoesToTheAccessPage() {
        launch(previous: "")
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 10))
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.staticTexts["Send a feeling"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Continue"].exists)
    }

    @MainActor
    func testNewsCardTurnsOnSnow() {
        launch(previous: "0.9")
        XCTAssertTrue(app.staticTexts["What’s new"].waitForExistence(timeout: 10))
        waitUntilStill(app.staticTexts["What’s new"])
        keepScreenshot("news")
        let snow = app.buttons["In front and behind"]
        let bottom = app.staticTexts["Save your way"]
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<6 where !bottom.isHittable { scroll.swipeUp() }
        waitUntilStill(bottom)
        keepScreenshot("news2")
        for _ in 0..<6 where !snow.isHittable { scroll.swipeDown() }
        waitUntilStill(snow)
        snow.tap()
        XCTAssertTrue(app.staticTexts["What’s new"].waitForNonExistence(timeout: 5))
        expect(app.buttons["Snow Globe"], selected: true)
    }

    @MainActor
    func testFirstLaunchExplainsTheAccess() {
        app.terminate()
        app.launchEnvironment["SIMULATED_ACCESS"] = "unknown"
        app.launch()
        XCTAssertTrue(app.staticTexts["Send a feeling"].waitForExistence(timeout: 10))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testWithoutAccess() {
        app.terminate()
        app.launchEnvironment["SIMULATED_ACCESS"] = "denied"
        app.launch()
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchEnvironment["SIMULATED_ACCESS"] = "silent"
        app.launch()
        XCTAssertTrue(app.staticTexts["Video will have no sound"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Record"].isEnabled)
    }

    @MainActor
    func testSlidersReplaceTheEffects() {
        app.buttons["Adjust effects"].tap()
        XCTAssertTrue(app.sliders["Amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["Size"].exists)
        XCTAssertTrue(app.sliders["Depth"].exists)
        XCTAssertTrue(app.sliders["Sound"].exists)
        keepScreenshot("sliders")
        XCTAssertFalse(app.buttons["Glass Hearts"].exists)
    }

    @MainActor
    func testSecondCameraWindowMovesTurnsAndScales() {
        app.buttons["Open second camera"].tap()
        let window = app.descendants(matching: .any)["selfieWindow"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        let start = window.frame
        let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: -120, dy: -90)))
        XCTAssertLessThan(window.frame.midX, start.midX - 80)
        XCTAssertLessThan(window.frame.midY, start.midY - 50)

        let moved = window.frame
        window.pinch(withScale: 1.6, velocity: 1.5)
        XCTAssertGreaterThan(window.frame.width, moved.width * 1.2)

        let scaled = window.frame
        window.rotate(0.6, withVelocity: 1)
        XCTAssertGreaterThan(window.frame.width, scaled.width * 1.05, "The tilted window needs a wider box")

        keepScreenshot("window")
        app.buttons["Close second camera"].tap()
        XCTAssertTrue(window.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testFrameStaysUntilTappedAgain() {
        let frames = app.buttons["Frames"], museum = app.buttons["Museum"]
        for selected in [false, true] {
            app.buttons["Stickers"].tap()
            XCTAssertTrue(frames.waitForExistence(timeout: 5))
            waitUntilStill(frames)
            frames.tap()
            XCTAssertTrue(museum.waitForExistence(timeout: 5))
            expect(museum, selected: selected)
            museum.tap()
            expect(museum, selected: !selected)
            keepScreenshot(selected ? "frameoff" : "frameon")
            app.buttons["Done"].tap()
            XCTAssertTrue(frames.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    private func showAllEffects(until tile: XCUIElement) {
        let more = app.buttons["More effects"]
        scrollEffects(to: more)
        more.tap()
        scrollEffects(to: tile)
    }

    /// Tiles outside the screen may not exist yet.
    @MainActor
    private func scrollEffects(to tile: XCUIElement) {
        let row = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.92))
        for _ in 0..<15 where !tile.exists || !app.frame.contains(tile.frame) {
            row.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.92)))
        }
    }

    @MainActor
    func testMoreEffectsOpenTheWholeLibrary() {
        let medals = app.buttons["Medals"], fewer = app.buttons["Fewer effects"]
        XCTAssertFalse(medals.exists)
        showAllEffects(until: medals)
        medals.tap()
        expect(medals, selected: true)
        keepScreenshot("more")
        scrollEffects(to: fewer)
        fewer.tap()
        XCTAssertTrue(app.buttons["More effects"].waitForExistence(timeout: 5))
        XCTAssertTrue(medals.exists)
    }

    @MainActor
    func testSelectionIsAroundTheBell() {
        let tile = app.buttons["Bell"], bell = app.descendants(matching: .any)["bell"].firstMatch
        if tile.waitForExistence(timeout: 2) { scrollEffects(to: tile) } else { showAllEffects(until: tile) }
        tile.tap()
        let remove = app.buttons["Remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        keepScreenshot("bell")
        XCTAssertEqual(remove.frame.midX, bell.frame.minX, accuracy: 60)
        XCTAssertEqual(remove.frame.midY, bell.frame.minY, accuracy: 60)
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
    }

    /// The app is closed in the middle of a recording: the next launch shows what was recorded.
    @MainActor
    func testRecordingSurvivesAKilledApp() {
        app.buttons["Record"].tap()
        XCTAssertTrue(app.buttons["Stop recording"].waitForExistence(timeout: 10))
        sleep(6)
        app.terminate()

        app.launchEnvironment.removeValue(forKey: "SKIP_LEFTOVERS")
        app.launch()
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 20))
        keepScreenshot("recovered")
        app.terminate()

        // Still not saved, so it is still there.
        app.launch()
        XCTAssertTrue(app.buttons["Retake"].waitForExistence(timeout: 20))
        while app.buttons["Retake"].waitForExistence(timeout: 5) {
            app.buttons["Retake"].tap()
            app.buttons["Discard"].firstMatch.tap()
            sleep(2)
        }
        app.terminate()

        app.launch()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Share"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testStickerAndCaptionInOneFrame() {
        app.buttons["Stickers"].tap()
        let heart = app.buttons["Heart"]
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        waitUntilStill(heart)
        heart.tap()
        expect(heart, selected: true)
        keepScreenshot("stickers")
        app.buttons["Done"].tap()

        app.buttons["Text"].tap()
        XCTAssertTrue(app.buttons["Gold"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        app.typeText("Hello")
        app.buttons["Gold"].tap()
        app.sliders["Weight"].adjust(toNormalizedSliderPosition: 0.8)
        keepScreenshot("caption")
        app.buttons["Done"].tap()

        let layers = app.descendants(matching: .any).matching(identifier: "layer")
        XCTAssertTrue(layers.element(boundBy: 1).waitForExistence(timeout: 20))
        XCTAssertEqual(layers.count, 2)

        keepScreenshot("layers")

        let caption = layers.matching(NSPredicate(format: "label == 'Hello'")).firstMatch, before = caption.frame
        let handle = app.descendants(matching: .any)["turnHandle"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        handle.press(forDuration: 0.1, thenDragTo: handle.withOffset(CGVector(dx: 40, dy: 60)))
        keepScreenshot("turned")
        XCTAssertGreaterThan(caption.frame.height, before.height * 1.2, "The handle turns and scales")
        XCTAssertEqual(caption.frame.midX, before.midX, accuracy: 8)
        app.buttons["Remove"].tap()
        XCTAssertTrue(layers.element(boundBy: 1).waitForNonExistence(timeout: 5))
        XCTAssertEqual(layers.count, 1)
    }

    @MainActor
    func testSwitchesToTheOtherCamera() {
        app.buttons["Switch camera"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Switch camera"].isEnabled)
    }

    @MainActor
    func testLongCaptionKeepsTheButtons() {
        XCTAssertTrue(app.buttons["Text"].waitForExistence(timeout: 10))
        app.buttons["Text"].tap()
        if app.buttons["Continue"].waitForExistence(timeout: 1) { app.buttons["Continue"].tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        app.typeText("Happy birthday to you and to everybody who came to our big party today, we love you all very much")
        sleep(1)
        keepScreenshot("longcaption")
        let done = app.buttons["Done"]
        XCTAssertTrue(app.frame.contains(done.frame) && done.isHittable)
        done.tap()
        XCTAssertTrue(app.descendants(matching: .any)["layer"].firstMatch.waitForExistence(timeout: 20))
    }

    @MainActor
    func testFreeVersionLocksEffectsAndMarksTheVideo() {
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "SIMULATED_PRO")
        app.launch()
        let tree = app.buttons["Christmas Tree"], record = app.buttons["Record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        app.buttons["Stickers"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        sleep(1)
        keepScreenshot("stickerlocks")
        app.buttons["Done"].tap()
        tree.tap()
        XCTAssertTrue(tree.isSelected)
        record.tap()
        let alert = app.alerts["Turn off paid effects to record"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        keepScreenshot("locked")
        alert.buttons["Turn off"].tap()
        XCTAssertFalse(tree.isSelected)
        // The mark is on the camera before and while recording. A tap opens the purchase and the recording goes on.
        let mark = app.buttons["watermark"], keep = app.buttons["Keep the free version"]
        XCTAssertTrue(mark.waitForExistence(timeout: 3))
        sleep(1)
        keepScreenshot("cameramark")
        mark.tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 3))
        keep.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 3))
        record.tap()
        XCTAssertTrue(app.buttons["Stop recording"].waitForExistence(timeout: 3))
        sleep(1)
        keepScreenshot("recordingmark")
        mark.tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 3))
        keep.tap()
        XCTAssertTrue(app.buttons["Stop recording"].waitForExistence(timeout: 3))
        XCTAssertTrue(keep.waitForNonExistence(timeout: 3))
        app.buttons["Stop recording"].tap()
        XCTAssertTrue(app.buttons["removeMark"].waitForExistence(timeout: 10))
        keepScreenshot("mark")
        mark.tap()
        XCTAssertTrue(app.staticTexts["EmotionalCam Pro"].waitForExistence(timeout: 3))
        sleep(2)
        keepScreenshot("pro")
        app.buttons["Keep the free version"].tap()
        XCTAssertTrue(app.buttons["removeMark"].waitForExistence(timeout: 3))
    }
}
