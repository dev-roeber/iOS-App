import XCTest

final class ReleaseSmokeTests: XCTestCase {
    @MainActor private func launch(seed: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-smoke", "-onboardingDone", "YES", "-weatherEnabled", "NO",
                               "-autoTitles", "NO", "-spotlightIndex", "NO", "-showPhotos", "NO",
                               "-showContours", "NO", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if seed { app.launchArguments.append("--seed-synthetic") }
        app.launch()
        return app
    }

    @MainActor private func require(_ element: XCUIElement, in app: XCUIApplication,
                                    timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line) {
        guard !element.waitForExistence(timeout: timeout) else { return }
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "Accessibility hierarchy"; hierarchy.lifetime = .keepAlways; add(hierarchy)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Failure screen"; shot.lifetime = .keepAlways; add(shot)
        XCTFail("Missing element: \(element)", file: file, line: line)
    }

    @MainActor private func tab(_ label: String, english: String, app: XCUIApplication) -> XCUIElement {
        // Newer tab bars need not expose the legacy TabBar element type.
        let predicate = NSPredicate(format: "label == %@ OR label == %@", label, english)
        return app.buttons.matching(predicate).firstMatch
    }

    @MainActor func testEmptyNavigation() {
        let app = launch(seed: false)
        let stats = tab("Statistik", english: "Statistics", app: app)
        require(stats, in: app); stats.tap()
        require(app.staticTexts.matching(NSPredicate(format: "label == %@ OR label == %@", "Noch keine Statistik", "No statistics yet")).firstMatch, in: app)
        let days = tab("Tage", english: "Days", app: app)
        require(days, in: app); days.tap()
        require(app.staticTexts.matching(NSPredicate(format: "label == %@ OR label == %@", "Noch keine Tage", "No days yet")).firstMatch, in: app)
        let more = tab("Mehr", english: "More", app: app)
        require(more, in: app); more.tap()
        require(app.navigationBars.matching(NSPredicate(format: "identifier == %@ OR identifier == %@", "Mehr", "More")).firstMatch, in: app)
    }

    @MainActor func testCheckedStatisticsAndWrapped() {
        let app = launch(seed: true)
        let stats = tab("Statistik", english: "Statistics", app: app)
        require(stats, in: app); stats.tap()
        let checked = app.descendants(matching: .any)["stats.checked"].firstMatch
        require(checked, in: app)
        let wrapped = app.descendants(matching: .any)["stats.wrapped"].firstMatch
        for _ in 0..<6 { if wrapped.isHittable { break }; app.swipeUp() }
        require(wrapped, in: app)
        XCTAssertTrue(wrapped.isHittable)
        wrapped.tap()
        let create = app.buttons["wrapped.create"]
        require(create, in: app); create.tap()
        let page = app.descendants(matching: .any)["wrapped.page"].firstMatch
        for _ in 0..<4 { if page.exists { break }; app.swipeUp() }
        require(page, in: app)
    }
}
