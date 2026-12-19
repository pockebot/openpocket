import XCTest

@MainActor
final class OpenPocketUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("OpenPocket UI tests write isolated fixtures and require an iOS simulator.")
        #else
        continueAfterFailure = false
        #endif
    }

    private func launch() {
        app.launchEnvironment["OPENPOCKET_UI_TEST_ID"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.buttons["settings.open"].waitForExistence(timeout: 8))
    }

    private func tap(_ id: String) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 5), id)
        if !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id)
        button.tap()
    }

    private func expect(_ id: String, containing content: String) {
        let item = app.staticTexts[id]
        let condition = NSPredicate(format: "exists == true AND label CONTAINS %@", content)
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: item)], timeout: 5)
        XCTAssertEqual(result, .completed, id)
    }

    private func confirm() {
        let button = app.buttons["task.confirm"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        tap("task.confirm")
    }

    private func runExample(_ name: String) {
        tap("sample." + name)
        tap("task.start")
    }

    private func capture(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testCalculationAndScreenTool() {
        launch()
        capture("01-home")
        tap("screen.open")
        XCTAssertTrue(app.navigationBars["画面助手"].waitForExistence(timeout: 5))
        capture("02-screen")
        tap("完成")
        runExample("calculate")
        expect("task.phase", containing: "已完成")
        expect("task.result.0", containing: "= 60")
        capture("03-calculation")
    }

    func testSaveTwiceSearchAndReload() {
        launch()
        runExample("workspace")
        expect("task.review", containing: "周五开会")
        capture("04-note-approval")
        confirm()
        expect("task.review", containing: "准备演示")
        confirm()
        expect("task.phase", containing: "已完成")
        expect("task.result.1", containing: "准备演示")
        capture("05-saved")
        app.terminate()
        app.launch()
        runExample("search")
        expect("task.result.0", containing: "周五开会")
        tap("口袋")
        XCTAssertTrue(app.buttons["标记为已完成"].waitForExistence(timeout: 5))
        tap("标记为已完成")
        XCTAssertTrue(app.buttons["标记为未完成"].waitForExistence(timeout: 5))
        capture("06-workspace")
        app.terminate()
        app.launch()
        tap("口袋")
        XCTAssertTrue(app.buttons["标记为未完成"].waitForExistence(timeout: 5))
    }

    func testHomeRevokesPendingApproval() {
        launch()
        runExample("workspace")
        expect("task.review", containing: "周五开会")
        let originalApproval = app.buttons["task.confirm"]
        XCTAssertTrue(originalApproval.waitForExistence(timeout: 5))
        capture("13-before-home")

        XCUIDevice.shared.press(.home)
        let background = XCTNSPredicateExpectation(
            predicate: NSPredicate { [app] _, _ in
                app.state == .runningBackground || app.state == .runningBackgroundSuspended
            },
            object: app
        )
        XCTAssertEqual(XCTWaiter.wait(for: [background], timeout: 8), .completed)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 8))
        expect("task.phase", containing: "已停止")
        XCTAssertFalse(originalApproval.exists)
        XCTAssertFalse(app.staticTexts["task.review"].exists)
        XCTAssertFalse(app.staticTexts["task.result.0"].exists)
        capture("14-after-home")

        tap("口袋")
        XCTAssertTrue(app.staticTexts["还没有记录"].waitForExistence(timeout: 5))
        tap("助手")
        tap("task.start")
        expect("task.review", containing: "周五开会")
        XCTAssertFalse(app.staticTexts["task.result.0"].exists)
        tap("task.decline")
        expect("task.phase", containing: "已停止")
    }

    func testStopAfterFirstWrite() {
        launch()
        runExample("workspace")
        confirm()
        expect("task.review", containing: "准备演示")
        tap("task.stop")
        expect("task.phase", containing: "已停止")
        expect("task.result.0", containing: "周五开会")
        XCTAssertFalse(app.staticTexts["task.result.1"].exists)
        tap("口袋")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "周五开会"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["标记为已完成"].exists)
    }

    func testDeviceActionsRequireApproval() {
        launch()
        runExample("maps")
        expect("task.review", containing: "上海博物馆")
        capture("07-map-review")
        tap("task.decline")
        expect("task.phase", containing: "已停止")
        tap("task.clear")
        runExample("remind")
        expect("task.review", containing: "300 秒")
        tap("task.decline")
        expect("task.phase", containing: "已停止")
        XCTAssertFalse(app.staticTexts["task.result.0"].exists)
    }

    func testSelfTestSheet() {
        launch()
        tap("settings.open")
        tap("settings.acceptance")
        let success = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "通过")).firstMatch
        XCTAssertTrue(success.waitForExistence(timeout: 8))
        let totals = success.label.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
        XCTAssertEqual(totals.count, 2)
        XCTAssertEqual(totals.first, totals.last)
        XCTAssertNotEqual(totals.first, "0")
        capture("08-self-test")
    }

    func testOCRReviewSave() {
        launch()
        tap("screen.open")
        tap("screen.fixture")
        let query = app.textFields["screen-search"]
        XCTAssertTrue(query.waitForExistence(timeout: 30))
        query.tap()
        query.typeText("Gate")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "找到 1 行"))
            .firstMatch.waitForExistence(timeout: 5))
        capture("09-ocr-matches")
        tap("整理全部匹配行")
        tap("保存笔记")
        XCTAssertTrue(app.staticTexts["笔记已保存。"].waitForExistence(timeout: 5))
        tap("完成")
        tap("口袋")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Gate"))
            .firstMatch.waitForExistence(timeout: 5))
        capture("10-ocr-saved")
    }

    func testOfflineBrowser() {
        launch()
        tap("browser.open")
        tap("browser.run")
        expect("browser.done", containing: "已完成 4 步")
        capture("11-web")
    }

    func testSaveAndReuseSkill() {
        launch()
        tap("sample.calculate")
        tap("skills.open")
        let name = app.textFields["skill.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Estimate")
        tap("skill.save")
        XCTAssertTrue(app.buttons["skill.use.Estimate"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tap("skills.open")
        capture("12-skills")
        tap("skill.use.Estimate")
        XCTAssertFalse(app.staticTexts["task.phase"].exists)
        tap("task.start")
        expect("task.result.0", containing: "= 60")
    }

    func testKeychainSettingsAndCloudConsent() {
        launch()
        tap("settings.open")
        let model = app.textFields["model.name"]
        let key = app.secureTextFields["model.key"]
        app.swipeUp()
        XCTAssertTrue(model.waitForExistence(timeout: 5))
        model.tap()
        model.typeText("test-model")
        key.tap()
        key.typeText("fake-key-only")
        tap("model.save")
        XCTAssertTrue(app.alerts["已保存模型配置"].waitForExistence(timeout: 5))
        tap("好")
        app.terminate()
        app.launch()
        let input = app.descendants(matching: .any)["task.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("Explain gravity")
        tap("task.start")
        expect("task.review", containing: "Explain gravity")
        expect("task.review", containing: "test-model")
        tap("task.decline")
        expect("task.phase", containing: "已停止")
        tap("settings.open")
        app.swipeUp()
        tap("model.clear")
        tap("移除")
        XCTAssertTrue(app.buttons["settings.open"].waitForExistence(timeout: 5))
        tap("task.start")
        expect("task.phase", containing: "未完成")
        XCTAssertFalse(app.buttons["task.confirm"].exists)
    }
}
