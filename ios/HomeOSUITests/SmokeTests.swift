import XCTest

/// Launch smoke tests. `--uitesting` starts signed out, in English, with a fresh database.
final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--uitesting"]
        app.launch()
        return app
    }

    private func screenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testLaunchShowsSignIn() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["auth.title"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["auth.title"].label, "HomeOS")
        XCTAssertTrue(app.buttons["auth.submit"].exists)
        sleep(1) // let the entrance animation settle for the screenshot
        screenshot("01-sign-in")
    }

    func testRegisterOpensShellAndTabs() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["auth.title"].waitForExistence(timeout: 15))

        app.buttons["auth.toggle"].tap()
        let name = app.textFields["auth.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Laura")
        let email = app.textFields["auth.email"]
        email.tap(); email.typeText("laura@example.com")
        let password = app.secureTextFields["auth.password"]
        password.tap(); password.typeText("secret123")
        let confirm = app.secureTextFields["auth.confirm"]
        confirm.tap(); confirm.typeText("secret123")
        app.buttons["auth.submit"].tap()

        let more = app.buttons["tab.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 20), "Main shell did not appear after registering")
        sleep(1)
        screenshot("02-home")

        more.tap()
        let settings = app.buttons["more.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        screenshot("03-more")

        settings.tap()
        XCTAssertTrue(app.buttons["settings.signOut"].waitForExistence(timeout: 5))
        screenshot("04-settings")

        app.buttons["tab.finance"].tap()
        sleep(1)
        screenshot("05-finance")
    }
}
