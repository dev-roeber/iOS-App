import XCTest

final class ReleaseSmokeTests: XCTestCase {
    @MainActor private func launch(seed:Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-smoke","-onboardingDone","YES","-weatherEnabled","NO",
                               "-autoTitles","NO","-spotlightIndex","NO","-showPhotos","NO",
                               "-showContours","NO","-AppleLanguages","(de)","-AppleLocale","de_DE"]
        if seed { app.launchArguments.append("--seed-synthetic") }
        app.launch()
        return app
    }

    @MainActor func testEmptyNavigation() {
        let app = launch(seed:false)
        let stats = app.tabBars.buttons["Statistik"]
        XCTAssertTrue(stats.waitForExistence(timeout:15))
        stats.tap()
        XCTAssertTrue(app.staticTexts["Noch keine Statistik"].waitForExistence(timeout:15))
        app.tabBars.buttons["Tage"].tap()
        XCTAssertTrue(app.staticTexts["Noch keine Tage"].waitForExistence(timeout:10))
        app.tabBars.buttons["Mehr"].tap()
        XCTAssertTrue(app.navigationBars["Mehr"].waitForExistence(timeout:10))
    }

    @MainActor func testCheckedStatisticsAndWrapped() {
        let app = launch(seed:true)
        let stats = app.tabBars.buttons["Statistik"]
        XCTAssertTrue(stats.waitForExistence(timeout:15)); stats.tap()
        let wrapped = app.descendants(matching:.any)["stats.wrapped"].firstMatch
        let checked = app.descendants(matching:.any)["stats.checked"].firstMatch
        for _ in 0..<4 {
            if checked.exists || wrapped.isHittable { break }
            app.swipeUp()
        }
        for _ in 0..<6 {
            if wrapped.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(wrapped.waitForExistence(timeout:20))
        XCTAssertTrue(wrapped.isHittable)
        wrapped.tap()
        let create = app.buttons["wrapped.create"]
        XCTAssertTrue(create.waitForExistence(timeout:15)); create.tap()
        let page = app.descendants(matching:.any)["wrapped.page"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout:20))
    }
}
