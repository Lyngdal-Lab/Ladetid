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
        open([]); XCTAssert(app.scrollViews["timer"].firstMatch.waitForExistence(timeout: 120)); sleep(5)
        shot("1-forside")
        // Rul langsomt, så kortene lander samme sted hver gang
        let w = app.windows.firstMatch
        func scroll(_ by: CGFloat) {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5 + by / 2))
                .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5 - by / 2)), withVelocity: .slow, thenHoldForDuration: 0.6)
            sleep(3)
        }
        scroll(0.4); shot("2-uge"); scroll(0.4); shot("3-ladetid"); scroll(0.4)
        // Rul lidt i grafen, så både kendte priser og prognose er med
        let g = app.descendants(matching: .any)["graf"].firstMatch
        g.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: g.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.6)
        sleep(3); shot("4-graf")
        open(["-steder"]); shot("5-steder")
        open(["-om"]); shot("6-om")
        open(["-widget"]); shot("7-widget")
        print("RESULTAT butik: færdig")
    }
}
