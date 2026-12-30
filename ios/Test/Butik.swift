// Tager billederne til App Store i fuld opløsning. Kører kun fra .github/workflows/butik.yml
import XCTest

final class Butik: XCTestCase {
    let app = XCUIApplication()
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    func open(_ args: [String]) { app.terminate(); app.launchArguments = ["-demo"] + args; app.launch(); sleep(30) }

    func testBilleder() {
        continueAfterFailure = true
        // Kl. 4 er strømmen billig, så baggrunden er grøn. Alle tal er de rigtige for det tidspunkt
        open(["-kl", "4"]); let deadline = app.buttons["frist"].firstMatch
        XCTAssert(deadline.waitForExistence(timeout: 120)); sleep(5); shot("1-forside")
        deadline.tap(); sleep(3)
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "Lørdag"); sleep(3); shot("2-frist")
        app.buttons["frist-ok"].firstMatch.tap(); sleep(3)
        app.buttons["7 dage"].firstMatch.tap(); sleep(2)
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.72))
            .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.28)), withVelocity: .slow, thenHoldForDuration: 0.6)
        sleep(3); shot("3-uge")
        open(["-kl", "4", "-om"]); shot("4-om")
        open(["-kl", "4", "-widget"]); shot("5-widget")
        open(["-kl", "4"]); app.buttons["varsler"].firstMatch.tap(); sleep(3)
        for id in ["varsel-lad", "varsel-dyr"] {
            let s = app.switches[id].firstMatch
            s.switches.firstMatch.exists ? s.switches.firstMatch.tap() : s.tap()
            let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
            if ok.waitForExistence(timeout: 15) { ok.tap() }
            sleep(3)
        }
        shot("6-varsler")
        print("RESULTAT butik: færdig")
    }
}
