import XCTest

/// Mac-driven *comparison*, never an OpenPocket control receipt.
final class PocketCheck: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Never approve or dismiss a system prompt") { _ in
            XCTFail("STOP: unexpected system UI")
            return true
        }
    }

    private func clear(_ app: XCUIApplication) -> Bool {
        app.state == .runningForeground && !app.alerts.firstMatch.exists &&
            !app.sheets.firstMatch.exists && !app.secureTextFields.firstMatch.exists
    }

    func testOfflineSelector() {
        let app = XCUIApplication(bundleIdentifier: "ai.openpocket.mobile")
        app.launch()
        guard app.wait(for: .runningForeground, timeout: 8), clear(app),
              app.navigationBars["手机控制"].waitForExistence(timeout: 4) else {
            return XCTFail("STOP: wrong entry point")
        }
        let mode = app.segmentedControls.buttons["离线诊断"]
        guard mode.exists && mode.isHittable && clear(app) else {
            return XCTFail("STOP: missing offline selector")
        }
        mode.tap()
        guard app.staticTexts["lab.progression"].waitForExistence(timeout: 4),
              clear(app) else { return XCTFail("STOP: no offline target") }
        print("POCKET_CHECK: offline-mode")
    }

    func testEmptyVaultPreflight() {
        testOfflineSelector()
        let app = XCUIApplication(bundleIdentifier: "ai.openpocket.mobile")
        let prepare = app.buttons["lab.prepare"]
        guard clear(app), app.staticTexts["lab.progression"].exists else {
            return XCTFail("STOP: offline mode changed")
        }
        if !prepare.exists || !prepare.isHittable { app.swipeUp(velocity: .slow) }
        guard clear(app), prepare.waitForExistence(timeout: 3), prepare.isHittable else {
            return XCTFail("STOP: not at preflight")
        }
        prepare.tap()
        let compare = app.buttons["lab.compare"]
        if !compare.waitForExistence(timeout: 2), clear(app), app.buttons["lab.pair"].exists {
            app.swipeUp(velocity: .slow)
        }
        guard compare.waitForExistence(timeout: 5), app.buttons["lab.pair"].exists,
              clear(app), !app.buttons["lab.tunnel"].exists else {
            return XCTFail("STOP: comparison unavailable")
        }
        print("POCKET_CHECK: comparison-available")
    }

    private func hasReading(_ text: String, in app: XCUIApplication) -> Bool {
        // No hierarchy dump. Query only the expected reading, separate from
        // the keypad. Never echo actual labels, values or previous expressions.
        let expected = NSPredicate(format: "label == %@ OR value == %@", text, text)
        let frame = app.frame
        guard frame.width > 0, frame.height > frame.width else { return false }
        for kind in [XCUIElement.ElementType.staticText, .textField, .textView, .other] {
            let candidates = app.descendants(matching: kind).matching(expected).allElementsBoundByIndex
            for candidate in candidates {
                let r = candidate.frame
                if r.width > 0 && r.height > 0 && r.midY > frame.height * 0.23 &&
                    r.midY < frame.height * 0.405 && r.midX > frame.width * 0.36 { return true }
            }
        }
        return false
    }

    private func key(_ digit: String, in app: XCUIApplication) -> XCUIElement? {
        guard let n = Int(digit), (0...9).contains(n) else { return nil }
        let col = n == 0 ? 1 : (n - 1) % 3
        let row = n == 0 ? 3 : 2 - (n - 1) / 3
        let matches = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ OR identifier == %@", digit, digit)).allElementsBoundByIndex
        let size = app.frame.size
        let candidates = matches.filter {
            let f = $0.frame
            return abs(f.midX / size.width - (0.148 + CGFloat(col) * 0.235)) < 0.05 &&
                abs(f.midY / size.height - (0.556 + CGFloat(row) * 0.108)) < 0.035
        }
        guard candidates.count == 1, let element = candidates.first, element.isHittable else { return nil }
        return element
    }

    func testAppleCalculator() {
        let app = XCUIApplication(bundleIdentifier: "com.apple.calculator")
        app.activate()
        guard app.wait(for: .runningForeground, timeout: 6), clear(app) else {
            return XCTFail("STOP: calculator unavailable")
        }
        guard hasReading("0", in: app) else { return XCTFail("STOP: no confirmed zero") }
        let w = app.frame.width, h = app.frame.height
        // Inspect only the dedicated all-clear button. Do not read history
        // or emit any untrusted value in logs, even on a failed assertion.
        let candidates = app.descendants(matching: .any).allElementsBoundByIndex.filter {
            let r = $0.frame
            return (0.32...0.44).contains(r.midX / w) && (0.42...0.48).contains(r.midY / h)
                && r.width < w * 0.27
        }
        let labels = ["AC", "All Clear", "All clear", "全部清除", "清除所有内容", "全部清空", "清除全部",
                      "清除所有", "清除全部内容", "全部清除键", "全部清除按钮", "全清", "清空", "清除所有输入",
                      "allClear", "clearAll", "AllClear", "Clear All", "Clear all", "全部清除，AC"]
        guard let ac = candidates.first(where: { labels.contains($0.identifier) || labels.contains($0.label) }),
              ac.isHittable, clear(app) else {
            return XCTFail("STOP: no confirmed empty state")
        }
        let count = (0...9).filter { key(String($0), in: app) != nil }.count
        print("POCKET_CHECK: count-digit-matches-" + String(count))
        guard count == 10 else {
            return XCTFail("STOP: cannot identify digit keys")
        }
        let target = String(Int.random(in: 20...59))
        var prior = "0"
        for digit in target {
            guard clear(app), hasReading(prior, in: app),
                  let button = key(String(digit), in: app), clear(app) else {
                return XCTFail("STOP: keypad or prior reading mismatch")
            }
            button.tap()
            prior = prior == "0" ? String(digit) : prior + String(digit)
            guard clear(app), hasReading(prior, in: app) else {
                return XCTFail("STOP: input unconfirmed")
            }
            print("POCKET_CHECK: digit-verified")
        }
        print("POCKET_CHECK: verified-" + target)
    }
}
