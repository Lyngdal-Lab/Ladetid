// Lægger widgets på hjemmeskærmen i simulatoren og tager billeder undervejs.
// Fire prøver, så man kan se, om en fejl skyldes vores widget: Apples egen, den simplest mulige, vores lille og vores brede.
import XCTest

final class Hjemmeskaerm: XCTestCase {
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    /// Hjemmeskærmens procesnummer. Skifter det, er hjemmeskærmen genstartet.
    func pid() -> String { home.debugDescription.components(separatedBy: "pid: ").dropFirst().first?.components(separatedBy: ",").first ?? "?" }

    /// Trykker på den første knap, der findes, på dansk eller engelsk
    @discardableResult func tap(_ names: [String], _ step: String, tries: Int = 30) -> Bool {
        for _ in 0..<tries {
            for n in names where home.buttons[n].firstMatch.exists && home.buttons[n].firstMatch.isHittable {
                home.buttons[n].firstMatch.tap(); sleep(2); return true
            }
            sleep(1)
        }
        shot("fejl-" + step); return false
    }

    /// Tilføjer en widget: søg efter appen, og bladr frem til den ønskede side i listen. Fejler, hvis hjemmeskærmen genstarter.
    func addWidget(_ name: String, search text: String, page: Int) {
        continueAfterFailure = false
        XCUIDevice.shared.press(.home); sleep(3)
        let before = pid()
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 2.5); sleep(1)
        XCTAssert(tap(["Rediger", "Edit"], name + "-rediger"), "Fandt ikke Rediger")
        XCTAssert(tap(["Tilføj widget", "Add Widget"], name + "-liste"), "Fandt ikke Tilføj widget")
        // Den simulerede iPhone er langsom i skyen, så der skal ventes længe
        let search = home.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 120), "Intet søgefelt")
        search.tap(); search.typeText(text); sleep(3)
        let hit = home.collectionViews.cells.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        if hit.waitForExistence(timeout: 10) { hit.tap() } else { home.staticTexts[text].firstMatch.tap() }
        sleep(6)
        for _ in 0..<page { home.swipeLeft(); sleep(3) }
        shot(name + "-1-listen")
        XCTAssert(tap([" Tilføj widget", "Tilføj widget", " Add Widget", "Add Widget"], name + "-tilføj"), "Fandt ikke Tilføj")
        sleep(10); shot(name + "-2-tilføjet")
        tap(["Færdig", "Done", "OK"], name + "-færdig", tries: 5); sleep(8); shot(name + "-3-hjemme")
        let after = pid()
        print("RESULTAT \(name): hjemmeskærm \(before) -> \(after) \(before == after ? "OK" : "GENSTARTET")")
        XCTAssertEqual(before, after, "Hjemmeskærmen genstartede")
    }

    /// Widgets, der allerede ligger på hjemmeskærmen (se laeg_widget.py): virker knapperne, og bliver hjemmeskærmen oppe?
    func test0Direkte() {
        continueAfterFailure = false
        XCUIDevice.shared.press(.home); sleep(20); shot("direkte-1-timer")
        let before = pid()
        for (label, name) in [("Dage", "2-dage"), ("Døgn", "3-doegn"), ("Timer", "4-timer")] {
            let b = home.buttons[label].firstMatch
            if !b.waitForExistence(timeout: 90) { print(home.debugDescription); shot("fejl-" + name); XCTFail("Ingen knap: " + label) }
            b.tap(); sleep(15); shot("direkte-" + name)
        }
        // Tryk på stedets navn. Stederne er oprettet i test1Steder
        func name(_ n: String) -> XCUIElement { home.buttons[n + ", skift sted"].firstMatch }
        let from = name("Hjemme").exists ? "Hjemme" : "Sommerhus", to = from == "Hjemme" ? "Sommerhus" : "Hjemme"
        if !name(from).exists { print(home.debugDescription); XCTFail("Ingen knap med stedets navn") }
        name(from).tap()
        XCTAssert(name(to).waitForExistence(timeout: 60), "Widgetten skiftede ikke sted"); sleep(3); shot("direkte-5-sted")
        let after = pid()
        print("RESULTAT direkte: hjemmeskærm \(before) -> \(after) \(before == after ? "OK" : "GENSTARTET")")
        XCTAssertEqual(before, after, "Hjemmeskærmen genstartede")
    }

    func test1Apple() { addWidget("apple", search: "Reminders", page: 0) }
    func test2Kontrol() { XCUIApplication().launch(); sleep(6); addWidget("kontrol", search: "Ladetid", page: 2) }
    func test3Lille() { addWidget("lille", search: "Ladetid", page: 0) }
    func test4Bred() {
        addWidget("bred", search: "Ladetid", page: 1)
        for (label, name) in [("Dage", "dage"), ("Døgn", "doegn")] {
            let b = home.buttons[label].firstMatch
            XCTAssert(b.waitForExistence(timeout: 60), "Ingen knap: " + label)
            b.tap(); sleep(6); shot("bred-4-" + name)
        }
    }
}
