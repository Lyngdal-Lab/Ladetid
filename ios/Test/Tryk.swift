// Bruger appen som et menneske: ruller i timerne, trykker på en dag og trækker hen over grafen. Tager billeder undervejs.
import XCTest

final class Tryk: XCTestCase {
    let app = XCUIApplication()
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    func testForside() {
        continueAfterFailure = true
        app.launch()
        let hours = app.scrollViews["timer"].firstMatch
        XCTAssert(hours.waitForExistence(timeout: 120), "Ingen timestribe")
        sleep(5); shot("tryk-1-start")
        hours.swipeLeft(); sleep(4); shot("tryk-2-rullet")
        let day = app.buttons["dag-2"].firstMatch
        if !day.isHittable { app.swipeUp(); sleep(3) }
        XCTAssert(day.isHittable, "Ingen dag at trykke på")
        day.tap(); sleep(5); shot("tryk-3-dag")
        app.swipeUp(); sleep(2); app.swipeUp(); sleep(3); shot("tryk-4-nederst")
        let graph = app.descendants(matching: .any)["graf"].firstMatch
        XCTAssert(graph.exists, "Ingen graf")
        // Træk med fingeren. Den valgte time bliver stående bagefter
        let a = graph.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)), b = graph.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        a.press(forDuration: 0.6, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 1)
        sleep(3); shot("tryk-5-graf")
        XCTAssertFalse(app.staticTexts["Træk hen over grafen"].exists, "Grafen valgte ingen time")
        print("RESULTAT tryk: færdig")
    }
}
