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

    /// iPad på højkant: forsiden, kurven tæt på med en valgt dag, og "Om prognosen"
    func pad() {
        open(["-kl", "4", "-batteri"]); XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 120)); sleep(5); shot("1-forside")
        app.buttons["bedst-3"].firstMatch.tap(); sleep(4)
        let graph = app.descendants(matching: .any)["graf"].firstMatch
        graph.pinch(withScale: 2.5, velocity: 2); sleep(4); shot("2-kurve")
        open(["-kl", "4", "-om"]); shot("3-om")
        print("RESULTAT butik ipad: færdig")
    }

    func testBilleder() {
        continueAfterFailure = true
        // Kl. 4 er strømmen billig, så baggrunden er grøn. Alle tal er de rigtige for det tidspunkt
        if UIDevice.current.userInterfaceIdiom == .pad { return pad() }
        open(["-kl", "4", "-batteri"]); let deadline = app.buttons["frist"].firstMatch
        XCTAssert(deadline.waitForExistence(timeout: 120)); sleep(5); shot("1-forside")
        deadline.tap(); sleep(3)
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "I morgen"); sleep(3); shot("2-frist")
        app.buttons["frist-ok"].firstMatch.tap(); sleep(3)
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
