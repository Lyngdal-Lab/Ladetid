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
        for _ in 0..<30 {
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
        // Den simulerede iPhone er langsom i skyen, så der skal ventes længe
        let search = home.searchFields.firstMatch
        if !search.waitForExistence(timeout: 60) { shot("fejl-søg"); print(home.debugDescription); XCTFail("Intet søgefelt") }
        search.tap(); search.typeText("Ladetid"); sleep(3); shot("søg")
        let hit = home.collectionViews.cells.containing(NSPredicate(format: "label CONTAINS 'Ladetid'")).firstMatch
        if hit.waitForExistence(timeout: 5) { hit.tap() } else { home.staticTexts["Ladetid"].firstMatch.tap() }
        sleep(6); home.swipeLeft(); sleep(3); shot("galleri")  // næste størrelse er den brede
        tap([" Tilføj widget", "Tilføj widget", " Add Widget", "Add Widget"], "tilføj2")
        sleep(3); tap(["Færdig", "Done", "OK"], "færdig"); sleep(8); shot("timer")
        let days = home.buttons["Dage"].firstMatch
        if !days.waitForExistence(timeout: 60) { shot("fejl-dage"); print(home.debugDescription); XCTFail("Ingen Dage-knap") }
        days.tap(); sleep(5); shot("dage")
        home.buttons["Døgn"].firstMatch.tap(); sleep(5); shot("doegn")
    }
}
