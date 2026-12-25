// Lægger widgetten på hjemmeskærmen i simulatoren og tager billeder af den, både Timer og Dage.
import XCTest

final class Hjemmeskaerm: XCTestCase {
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    /// Trykker på den første knap, der findes, på dansk eller engelsk
    func tap(_ names: [String], _ step: String) {
        for _ in 0..<8 {
            for n in names where home.buttons[n].firstMatch.exists && home.buttons[n].firstMatch.isHittable {
                home.buttons[n].firstMatch.tap(); sleep(2); return
            }
            sleep(1)
        }
        shot("fejl-" + step); print(home.debugDescription); XCTFail("Fandt ikke " + step)
    }

    func testWidget() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch(); sleep(6); shot("app")
        XCUIDevice.shared.press(.home); sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 2.5); sleep(1)
        tap(["Rediger", "Edit"], "rediger")
        tap(["Tilføj widget", "Add Widget"], "tilføj")
        let search = home.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 10)); search.tap(); search.typeText("Ladetid"); sleep(3); shot("søg")
        let hit = home.collectionViews.cells.containing(NSPredicate(format: "label CONTAINS 'Ladetid'")).firstMatch
        if hit.waitForExistence(timeout: 5) { hit.tap() } else { home.staticTexts["Ladetid"].firstMatch.tap() }
        sleep(4); shot("galleri")
        tap([" Tilføj widget", "Tilføj widget", " Add Widget", "Add Widget"], "tilføj2")
        sleep(2); XCUIDevice.shared.press(.home); sleep(8); shot("timer")
        let days = home.buttons["Dage"].firstMatch
        XCTAssert(days.waitForExistence(timeout: 10)); days.tap(); sleep(5); shot("dage")
        home.buttons["Døgn"].firstMatch.tap(); sleep(5); shot("doegn")
    }
}
