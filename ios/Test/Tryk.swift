// Bruger appen som et menneske, fra den åbnes første gang. Tager billeder undervejs. Kør udvalgte med [kun ...] i beskeden.
import XCTest

final class Tryk: XCTestCase {
    let app = XCUIApplication()
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    /// Skriver i et felt. Tastaturet er langsomt i skyen, så tryk igen, hvis det ikke kommer
    func type(_ f: XCUIElement, _ text: String) {
        for _ in 0..<4 {
            f.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 15) { break }
        }
        sleep(2)
        f.typeText(text)
        // Bogstaverne kan komme op til et halvt minut for sent på den langsomme Mac
        for _ in 0..<8 where f.value as? String != text { sleep(5) }
        if f.value as? String != text { print("RESULTAT tastatur: skrev \(f.value ?? "") i stedet for \(text)") }
    }

    /// Er netselskabet fundet? Er Green Power Denmarks opslag nede, vælges det første i reserven, så resten af prøven kan køre
    func answered(_ answer: XCUIElement) -> Bool {
        if answer.label.hasPrefix("Fundet") { return true }
        guard answer.label.hasPrefix("Opslaget svarer ikke") else { return false }
        print("RESULTAT opslaget er nede, reserven bruges")
        let hit = app.buttons.matching(identifier: "muligt").firstMatch
        if hit.waitForExistence(timeout: 5) { hit.tap(); sleep(2) }
        return answer.label.hasPrefix("Valgt") || answer.label.contains("det er valgt")
    }

    /// Skriver en adresse, og venter på svaret
    func find(_ address: String) {
        let f = app.textFields["adresse"].firstMatch
        XCTAssert(f.waitForExistence(timeout: 60), "Intet adressefelt")
        type(f, address)
        app.buttons["Find"].firstMatch.tap()
        let answer = app.staticTexts["svar"].firstMatch
        _ = answer.waitForExistence(timeout: 40)
        print("RESULTAT adresse \(address): \(answer.exists ? answer.label : "intet svar")")
        if !answer.exists || !answered(answer) { shot("fejl-adresse"); XCTFail("Fandt ikke " + address) }
    }

    /// Stedets navn øverst på forsiden
    func title(_ name: String) -> XCUIElement { app.buttons[name + ", skift sted"].firstMatch }

    /// Velkomst, et sted mere, skift mellem dem og en frist
    func test1Steder() {
        continueAfterFailure = false
        app.launch()
        XCTAssert(app.buttons["Kom i gang"].waitForExistence(timeout: 120), "Ingen velkomst")
        sleep(3); shot("a1-velkomst")
        find("Rådhuspladsen 2, 8000"); shot("a2-fundet")
        app.buttons["Kom i gang"].tap()
        XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 60), "Ingen forside")
        app.buttons["Steder"].tap(); app.buttons["Tilføj sted"].firstMatch.tap(); sleep(2)
        type(app.textFields["navn"].firstMatch, "Sommerhus")
        app.typeText("\n"); sleep(2)  // luk tastaturet
        find("Algade 1, 4500"); shot("a3-nyt-sted")
        app.buttons["Gem"].tap(); sleep(3); shot("a4-steder")
        app.buttons["Færdig"].firstMatch.tap(); sleep(3); shot("a5-sommerhus")
        // Stryg tilbage til det første sted, på prisen øverst
        let top = app.windows.firstMatch
        top.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.22)).press(forDuration: 0.05, thenDragTo: top.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.22)))
        sleep(3); shot("a6-hjemme")
        XCTAssert(title("Hjemme").isHittable, "Strygning skiftede ikke sted")
        print("RESULTAT steder: færdig")
    }

    /// Tryk på stedets navn, og vælg det andet sted i menuen. De to steder bliver gemt, så widgetten også kan bruge dem
    func test4Skift() {
        continueAfterFailure = false
        app.launchArguments = ["-to-steder"]
        app.launch()
        XCTAssert(title("Hjemme").waitForExistence(timeout: 120), "Navnet kan ikke trykkes på"); sleep(3); shot("d1-hjemme")
        title("Hjemme").tap(); sleep(4); shot("d2-menu")
        app.buttons["Sommerhus"].firstMatch.tap(); sleep(5); shot("d3-valgt")
        XCTAssert(title("Sommerhus").waitForExistence(timeout: 20) && title("Sommerhus").isHittable, "Menuen skiftede ikke sted")
        print("RESULTAT skift: færdig")
    }

    /// Timer, dage, frist og graf. Stederne fra test1Steder skal være husket
    func test2Forside() {
        continueAfterFailure = true
        if !app.launchArguments.contains("-demo") { app.launchArguments = ["-demo"] }   // så den også kan køre alene, uden velkomsten
        app.launch()
        XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 120), "Ingen forside")
        // Bedste tidspunkt at lade skal stå øverst, så fristen kan vælges uden at rulle
        sleep(5); shot("b0-top")
        // Usikkerheden ligger bag et tryk, når rådet bygger på prognosen
        let unsure = app.buttons["usikkerhed"].firstMatch
        if unsure.exists { unsure.tap(); sleep(2); shot("b0b-usikkerhed"); unsure.tap(); sleep(2) } else { print("RESULTAT kendt pris, intet at folde ud") }
        let menu = app.buttons["frist"].firstMatch
        XCTAssert(menu.isHittable, "Bedste tidspunkt er ikke synligt uden at rulle")
        menu.tap(); sleep(2); shot("b3-frist")
        let wheels = app.pickerWheels, advice = app.descendants(matching: .any)["frist-raad"].firstMatch
        for h in ["kl. 05", "kl. 07"] {
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: "I morgen"); sleep(1)
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: h); sleep(2)
            print("RESULTAT råd ved \(h): \(advice.label)"); XCTAssert(advice.label.contains("i morgen") || advice.label.contains("i dag"), "Dagen hoppede"); if h == "kl. 05" { shot("b4b-klokkeslaet") }
        }
        app.buttons["frist-ok"].firstMatch.tap(); sleep(3); shot("b4-frist-valgt"); print("RESULTAT frist: \(menu.label)")
        XCTAssert(menu.label.contains("I morgen kl. 07"), "Fristen blev \(menu.label)")
        let before = app.buttons["Flere timer"].firstMatch.value as? String ?? ""
        app.buttons["Flere timer"].firstMatch.tap(); sleep(2); shot("b1-flere-timer")
        XCTAssert(app.buttons["Flere timer"].firstMatch.value as? String != before, "Plus ændrede ikke antal timer")
        app.buttons["Færre timer"].firstMatch.tap(); sleep(2)
        // Bedste periode hver dag. Et tryk skal rulle op til grafen
        for _ in 0..<3 where !menu.isHittable { app.swipeDown(); sleep(2) }
        menu.tap(); sleep(2); app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "Når som helst"); sleep(1); app.buttons["frist-ok"].firstMatch.tap(); sleep(3)
        let daily = app.buttons["bedst-3"].firstMatch
        for _ in 0..<4 where !daily.isHittable { app.swipeUp(velocity: .slow); sleep(3) }
        XCTAssert(daily.exists, "Ingen bedste periode for dag 4"); shot("b8-hver-dag")
        print("RESULTAT hver dag: \(daily.label)")
        daily.tap(); sleep(4); shot("b9-hver-dag-tryk")
        let graph = app.descendants(matching: .any)["graf"].firstMatch
        XCTAssert(graph.isHittable, "Et tryk på en periode viste ikke grafen")
        XCTAssertFalse(app.staticTexts["De næste dage"].exists, "Den gamle tabel er der stadig")
        XCTAssert(graph.exists, "Ingen graf")
        // Tryk på en time, og rul derefter hen til prognosen
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        sleep(3); shot("b5-graf")
        XCTAssertFalse(app.staticTexts["Tryk på en time"].exists, "Grafen valgte ingen time")
        graph.swipeLeft(velocity: .slow); sleep(3); shot("b6-graf-rullet")
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap(); sleep(3); shot("b7-prognose")
        // Hele ugen som felter, og et tryk på en periode, mens den er vist
        for _ in 0..<3 where !app.buttons["7 dage"].firstMatch.isHittable { app.swipeDown(velocity: .slow); sleep(2) }
        app.buttons["7 dage"].firstMatch.tap(); sleep(3)
        let week = app.descendants(matching: .any)["uge"].firstMatch
        XCTAssert(week.exists, "Ingen uge"); shot("h1-uge")
        week.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.55)).tap(); sleep(2); shot("h2-uge-time")
        for _ in 0..<4 where !daily.isHittable { app.swipeUp(velocity: .slow); sleep(3) }
        daily.tap(); sleep(4); shot("h3-uge-periode")
        for _ in 0..<3 where !app.buttons["Graf"].firstMatch.isHittable { app.swipeDown(velocity: .slow); sleep(2) }
        app.buttons["Graf"].firstMatch.tap(); sleep(3); shot("h4-graf-igen")
        // Knib: tæt på, og bagefter hele ugen igen
        for _ in 0..<3 where !graph.isHittable { app.swipeDown(velocity: .slow); sleep(2) }
        graph.pinch(withScale: 5, velocity: 3); sleep(3); shot("h5-knebet-ind")
        graph.pinch(withScale: 0.1, velocity: -1.5); sleep(3); shot("h6-knebet-ud")
        print("RESULTAT forside: færdig")
    }

    /// Batteriet: regnestykket, gamle gemte steder, og at håndtag og timer følges ad
    func testCBatteri() {
        continueAfterFailure = true
        // Et sted gemt af version 1.2, uden batteri, skal stadig kunne læses
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"Gammelt","grid":"5790000610099","hours":6,"supplement":2,"kw":11}"#
        let was = try? JSONDecoder().decode(Place.self, from: Data(old.utf8))
        XCTAssertEqual(was?.hours, 6); XCTAssertEqual(was?.kwh, 66); XCTAssertEqual(was?.hasBattery, false); XCTAssertEqual(was?.maxHours, 12)
        var p = Place(); p.battery = 75; p.fitBattery(old: nil)
        XCTAssertEqual(p.hours, 4); XCTAssertEqual(p.to, 80); XCTAssertEqual(p.from, 28)
        p.charge(from: 40, to: 80); XCTAssertEqual(p.hours, 3); XCTAssertEqual(p.kwh, 33, accuracy: 0.5); XCTAssertEqual(p.duration, "3 t.")
        XCTAssertNil(was?.duration); p.charge(from: 40, to: 85); XCTAssertEqual(p.hours, 4); XCTAssertEqual(p.duration, "3 t. 25 min."); p.charge(from: 40, to: 80)
        p.charge(hours: 4); XCTAssertEqual(p.to, 93); p.charge(hours: 24); XCTAssertEqual(p.to, 100); XCTAssertEqual(p.kwh, 50, accuracy: 0.1)
        var slow = p; slow.kw = 3.7; slow.charge(from: 20, to: 90); slow.fitBattery(old: p); XCTAssertEqual(slow.hours, 16)
        let copy = try? JSONDecoder().decode(Place.self, from: JSONEncoder().encode(slow)); XCTAssertEqual(copy, slow)
        slow.battery = nil; slow.fitBattery(old: p); XCTAssertEqual(slow.hours, 12); XCTAssertFalse(slow.hasBattery)
        // Uden batteri må skyderen ikke være der
        app.launchArguments = ["-demo"]; app.launch()
        XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 120), "Ingen forside"); sleep(3)
        XCTAssertFalse(app.descendants(matching: .any)["batteri-til"].exists, "Skyderen er der uden batteri"); shot("c1-uden")
        app.terminate(); app.launchArguments = ["-demo", "-batteri"]; app.launch()
        let to = app.descendants(matching: .any)["batteri-til"].firstMatch, now = app.descendants(matching: .any)["batteri-nu"].firstMatch
        XCTAssert(to.waitForExistence(timeout: 120), "Ingen skyder"); sleep(4); shot("c2-batteri")
        let plus = app.buttons["Flere timer"].firstMatch
        func hours() -> Int { Int(plus.value as? String ?? "") ?? 0 }
        func drag(_ e: XCUIElement, _ x: CGFloat, _ dx: CGFloat) {
            let c = e.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
            c.press(forDuration: 0.2, thenDragTo: c.withOffset(CGVector(dx: dx, dy: 0))); sleep(3)
        }
        let h0 = hours(); drag(now, 0.85, 90); shot("c3-nu-trukket"); let h1 = hours()
        XCTAssertLessThan(h1, h0, "Mere strøm nu gav ikke færre timer")
        XCTAssert(title("Hjemme").isHittable, "Trækket skiftede sted")
        let t0 = to.value as? String; plus.tap(); sleep(2); shot("c4-plus")
        XCTAssertEqual(hours(), h1 + 1); XCTAssertNotEqual(to.value as? String, t0, "Plus flyttede ikke målet")
        drag(to, 0.15, -40); shot("c5-til-trukket")
        print("RESULTAT batteri: \(h0) -> \(h1) timer, nu \(now.value ?? ""), til \(to.value ?? "")")
        // Feltet under stedet
        app.buttons["Steder"].firstMatch.tap(); sleep(2); app.buttons["Indstillinger for Hjemme"].firstMatch.tap(); sleep(3)
        let field = app.textFields["batteri"].firstMatch
        for _ in 0..<4 where !field.isHittable { app.swipeUp(velocity: .slow); sleep(2) }
        XCTAssertEqual(field.value as? String, "75"); shot("c6-felt")
    }

    /// Fristen skal være der endnu, når appen har været lukket, for widgetten og varslerne bruger den
    func testDFrist() {
        continueAfterFailure = false
        app.launchArguments = ["-to-steder"]; app.launch()
        let menu = app.buttons["frist"].firstMatch
        XCTAssert(menu.waitForExistence(timeout: 120), "Ingen forside"); sleep(5); menu.tap(); sleep(3)
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "I morgen"); sleep(2); app.buttons["frist-ok"].firstMatch.tap(); sleep(3)
        let chosen = menu.label; XCTAssert(chosen.contains("I morgen"), chosen)
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssert(menu.waitForExistence(timeout: 120)); sleep(5); shot("f1-efter-genstart"); XCTAssertEqual(menu.label, chosen)
        // Eksemplet på widgetten skal vise det samme tidspunkt som forsiden
        app.terminate(); app.launchArguments = ["-widget"]; app.launch(); sleep(15); shot("f2-widget")
        print("RESULTAT frist husket: \(chosen)")
    }

    /// Billisten: alle søgningerne i bilsoegninger.txt skal give den rigtige bil øverst
    func testABiler() throws {
        let box = Bundle(for: Tryk.self), list = CarList(box)
        XCTAssertGreaterThan(list.cars.count, 480); XCTAssert(list.cars.allSatisfy { Place.batteryRange.contains($0.kwh) && $0.from >= 2008 && $0.to >= $0.from })
        let lines = try String(contentsOf: box.url(forResource: "bilsoegninger", withExtension: "txt")!, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }
        let t = Date()
        for l in lines { let f = l.split(separator: "|").map(String.init); XCTAssertEqual(list.search(f[0]).first?.title, f[1], f[0]) }
        // En hentet liste, der er ødelagt, for kort eller ældre, må ikke bruges
        XCTAssertEqual(list.bad, 0); XCTAssertGreaterThan(list.version, 20270000); XCTAssert(CarList(list.text).good(list))
        XCTAssert(CarList(list.text + "Ny|Bil||2027-|60|\n").good(list)); XCTAssertEqual(CarList(list.text + "Testla|Ny Bil||2027-|60|\n").search("testla ny bil").first?.title, "Testla Ny Bil")
        XCTAssertFalse(CarList(list.text + "Ny|Bil||2027-|abc|\n").good(list)); XCTAssertFalse(CarList("<html>404</html>").good(list)); XCTAssertFalse(CarList("").good(list))
        XCTAssertFalse(CarList(list.text.replacingOccurrences(of: "\(list.version)", with: "20260101")).good(list)); XCTAssertFalse(CarList(String(list.text.prefix(5000))).good(list))
        print("RESULTAT bilsøgning: \(lines.count) søgninger, \(Int(Date().timeIntervalSince(t) * 1000) / lines.count) ms hver")
        for q in ["xyz", "banan", "", "  ", ".", "min elbil"] { XCTAssert(list.search(q).isEmpty, q) }
    }

    /// Find bilen med stavefejl, vælg et batteri, og se, at tallet følger med
    func testDBil() {
        continueAfterFailure = false
        app.launchArguments = ["-to-steder"]; app.launch()
        XCTAssert(app.buttons["Steder"].firstMatch.waitForExistence(timeout: 120)); sleep(4)
        app.buttons["Steder"].firstMatch.tap(); sleep(2); app.buttons["Indstillinger for Hjemme"].firstMatch.tap(); sleep(3)
        let find = app.buttons["find-bil"].firstMatch
        for _ in 0..<4 where !find.isHittable { app.swipeUp(velocity: .slow); sleep(2) }
        shot("g1-felt"); find.tap(); sleep(4); shot("g2-tom")
        let box = app.searchFields.firstMatch
        XCTAssert(box.waitForExistence(timeout: 20)); type(box, "telsa modle 3 2022"); sleep(3); shot("g3-soegning")
        XCTAssert(app.buttons["bil-0"].firstMatch.label.contains("Tesla Model 3"), app.buttons["bil-0"].firstMatch.label)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'batteri-0-' AND label CONTAINS '75 kWh'")).firstMatch; print("RESULTAT valgt: \(row.label)"); row.tap(); sleep(3); shot("g4-valgt")
        XCTAssertEqual(app.textFields["batteri"].firstMatch.value as? String, "75"); XCTAssert(find.label.contains("Tesla Model 3, Long Range"), find.label)
        app.buttons["Gem"].firstMatch.tap(); sleep(2); app.buttons["Færdig"].firstMatch.tap(); sleep(3); shot("g5-forside")
        XCTAssert(app.descendants(matching: .any)["batteri-til"].firstMatch.exists, "Batteriet kom ikke på forsiden")
    }

    /// Ladeeffekten: et valg fra listen, og et tal man selv skriver. Tallet skal også være der bagefter
    func testEEffekt() {
        continueAfterFailure = false
        app.launchArguments = ["-to-steder"]; app.launch()
        func open() {
            XCTAssert(app.buttons["Steder"].firstMatch.waitForExistence(timeout: 120)); sleep(4)
            app.buttons["Steder"].firstMatch.tap(); sleep(2); app.buttons["Indstillinger for Hjemme"].firstMatch.tap(); sleep(3)
            for _ in 0..<4 where !pick.isHittable { app.swipeUp(velocity: .slow); sleep(2) }
        }
        func save() { app.buttons["Gem"].firstMatch.tap(); sleep(2); app.buttons["Færdig"].firstMatch.tap(); sleep(3) }
        func need(_ kwh: String) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Ca. \(kwh) kWh")).firstMatch.waitForExistence(timeout: 20) }
        var pick: XCUIElement { app.buttons["ladeeffekt"].firstMatch }
        open(); pick.tap(); sleep(2); shot("h1-liste")
        app.buttons["5,5 kW · 8 A"].firstMatch.tap(); sleep(2); save(); XCTAssert(need("22"), "4 timer med 5,5 kW")
        open(); pick.tap(); sleep(2); app.buttons["Skriv selv"].firstMatch.tap(); sleep(2)
        let own = app.textFields["egeneffekt"].firstMatch
        XCTAssertEqual(own.value as? String, "5,5"); own.tap(); sleep(3)
        own.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3)); sleep(2); own.typeText("5,2"); sleep(5); shot("h2-selv"); save()
        XCTAssert(need("21"), "4 timer med 5,2 kW"); shot("h3-forside")
        open(); XCTAssertEqual(own.value as? String, "5,2"); print("RESULTAT ladeeffekt: færdig")
    }

    /// Første start og forsiden med de ændringer, anmelderen foreslog
    func testHAnmelder() {
        app.launchArguments = ["-ny"]; app.launch()
        XCTAssert(app.buttons["Kom i gang"].waitForExistence(timeout: 120), "Ingen velkomst"); sleep(6); shot("m1-velkomst")
        XCTAssertFalse(app.buttons["Kom i gang"].isEnabled); XCTAssert(app.staticTexts["mangler"].exists)
        app.swipeUp(); sleep(2); shot("m2-velkomst-ned")
        app.terminate(); app.launchArguments = ["-demo", "-batteri", "-sikker"]; app.launch()
        XCTAssert(app.staticTexts["gaet"].firstMatch.waitForExistence(timeout: 120), "Ingen hjælp til batteriet"); sleep(6); shot("m3-forside")
        let now = app.descendants(matching: .any)["batteri-nu"].firstMatch, start = now.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 50, dy: 0))); sleep(2); shot("m4-trukket")
        XCTAssertFalse(app.staticTexts["gaet"].exists, "Hjælpen blev stående")
        app.swipeUp(velocity: .slow); sleep(3); shot("m5-graf")
        print("RESULTAT anmelder: færdig")
    }

    /// Opslaget af netselskab er nede: appen skal stadig kunne hjælpe
    func testGReserve() {
        app.launchArguments = ["-to-steder", "-opslag-nede"]
        app.launch()
        XCTAssert(app.buttons["Steder"].waitForExistence(timeout: 120), "Ingen forside")
        app.buttons["Steder"].tap(); app.buttons["Tilføj sted"].firstMatch.tap(); sleep(3)
        let f = app.textFields["adresse"].firstMatch, answer = app.staticTexts["svar"].firstMatch
        type(f, "Store Torv 1, 3700"); app.buttons["Find"].firstMatch.tap()
        XCTAssert(answer.waitForExistence(timeout: 60)); print("RESULTAT reserve 3700: \(answer.label)"); shot("k1-reserve")
        XCTAssert(answer.label.contains("TREFOR Øst"))
        f.tap(); f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30)); type(f, "Adelgade 44, 8660"); app.buttons["Find"].firstMatch.tap()
        let hit = app.buttons.matching(identifier: "muligt").firstMatch
        XCTAssert(hit.waitForExistence(timeout: 60)); shot("k2-reserve"); print("RESULTAT reserve 8660: \(hit.label)")
        XCTAssertFalse(app.staticTexts["TREFOR Øst (Bornholm)"].exists, "Det gamle netselskab blev stående")
        hit.tap(); sleep(2); shot("k3-reserve"); XCTAssert(answer.label.hasPrefix("Valgt: Dinel"), answer.label)
    }

    /// Widgetten i de tre visninger. Dage skal altid have den stiplede streg
    func testFWidget() {
        for (k, a) in [["-demo", "-widget", "-dage"], ["-demo", "-widget", "-doegn"], ["-demo", "-widget"]].enumerated() {
            app.terminate(); app.launchArguments = a; app.launch()
            XCTAssert(app.buttons["Døgn"].firstMatch.waitForExistence(timeout: 120)); sleep(6); shot("j\(k + 1)-widget")
        }
        print("RESULTAT widget: færdig")
    }

    /// iPad, på begge leder. Kør med [ipad] i beskeden
    func testDPad() throws {
        continueAfterFailure = true
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Kun til iPad")
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-demo", "-batteri"]; app.launch()
        let menu = app.buttons["frist"].firstMatch, day = app.buttons["bedst-3"].firstMatch, graph = app.descendants(matching: .any)["graf"].firstMatch
        XCTAssert(menu.waitForExistence(timeout: 120), "Ingen forside"); sleep(6); shot("p1-staaende")
        XCTAssert(menu.isHittable && day.isHittable, "Råd og dage kan ikke ses samtidig")
        XCTAssertLessThan(abs(menu.frame.midY - day.frame.midY), 500); XCTAssertGreaterThan(day.frame.minX, menu.frame.minX, "Kortene står ikke ved siden af hinanden")
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(6); shot("p2-liggende")
        for _ in 0..<3 where !day.isHittable { app.swipeUp(velocity: .slow); sleep(2) }
        day.tap(); sleep(4); shot("p3-dag-valgt"); XCTAssert(graph.isHittable, "Et tryk på en dag viste ikke grafen")
        graph.pinch(withScale: 4, velocity: 3); sleep(3); shot("p4-knebet")
        for _ in 0..<4 where !menu.isHittable { app.swipeDown(velocity: .slow); sleep(2) }
        menu.tap(); sleep(3); shot("p5-frist"); app.buttons["frist-ok"].firstMatch.tap(); sleep(2)
        app.buttons["Steder"].firstMatch.tap(); sleep(3); shot("p6-steder"); app.buttons["Indstillinger for Hjemme"].firstMatch.tap(); sleep(3); shot("p7-sted")
        app.terminate(); XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-demo", "-om"]; app.launch(); sleep(25); shot("p8-om")
        app.terminate(); app.launchArguments = ["-demo", "-widget"]; app.launch(); sleep(15); shot("p9-widget")
        print("RESULTAT ipad: færdig")
    }

    /// Stavefejl og halve adresser: tryk på det første forslag
    func test6Adresse() {
        continueAfterFailure = true
        app.launchArguments = ["-to-steder"]
        app.launch()
        XCTAssert(app.buttons["Steder"].waitForExistence(timeout: 120), "Ingen forside")
        for (i, text) in ["raadhuspladsn 2 aarhus", "algade nykøbing sj", "strandvejn 10 skagen"].enumerated() {
            if i == 0 { app.buttons["Steder"].tap() }
            app.buttons["Tilføj sted"].firstMatch.tap(); sleep(3)
            type(app.textFields["adresse"].firstMatch, text)
            let hit = app.buttons["forslag-0"].firstMatch
            // Uden forslag skal knappen Find stadig kunne klare det
            if hit.waitForExistence(timeout: 40) { print("RESULTAT forslag til \(text): \(hit.label)"); shot("f\(i)-forslag"); hit.tap() }
            else { print("RESULTAT ingen forslag til \(text)"); app.buttons["Find"].firstMatch.tap() }
            let answer = app.staticTexts["svar"].firstMatch
            _ = answer.waitForExistence(timeout: 40)
            print("RESULTAT svar til \(text): \(answer.exists ? answer.label : "intet svar")"); shot("f\(i)-svar")
            XCTAssert(answer.exists && answered(answer), "Fandt ikke " + text)
            XCTAssertFalse(hit.exists, "Forslagene blev stående")
            app.buttons["Annuller"].tap(); sleep(3)
        }
    }

    /// Advarslen om meget høje priser, vist med to opdigtede perioder
    func test5Fare() {
        app.launchArguments = ["-demo", "-fare", "-time", "47"]
        app.launch()
        XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 120), "Ingen forside")
        let text = app.descendants(matching: .any)["fare"].firstMatch
        XCTAssert(text.waitForExistence(timeout: 60), "Ingen advarsel")
        print("RESULTAT fare: \(text.label)")
        for _ in 0..<3 where !text.isHittable { app.swipeUp(); sleep(3) }
        shot("e1-uge")
        let graph = app.descendants(matching: .any)["graf"].firstMatch
        for _ in 0..<3 where !graph.isHittable { app.swipeUp(); sleep(3) }
        graph.swipeLeft(velocity: .slow); sleep(3); shot("e2-graf")
    }

    /// Baggrunden, når strømmen er dyr
    func testCFarve() {
        app.launchArguments = ["-demo", "-dyr"]
        app.launch()
        XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 120)); sleep(4); shot("w1-dyr")
    }

    /// Regnestykket bag varslerne på opdigtede priser, uden at bruge skærmen
    func testAPlan() {
        let zero = date("2026-12-30")!  // en onsdag, kl. 00
        func at(_ d: Int, _ h: Int) -> Date { zero.addingTimeInterval(Double(d * 24 + h) * 3600) }
        func forecast(_ price: (Int) -> Double) -> Forecast {
            let days = (0..<8).map { dayKey(at($0, 0)) }
            return Forecast(updated: "", areas: ["DK1": .init(rows: (0..<168).map { [at(0, $0).timeIntervalSince1970, price($0) / 1.25, price($0) / 1.25, price($0) / 1.25, $0 < 48 ? 1 : 0, 0] })],
                            fees: Dictionary(uniqueKeysWithValues: days.map { ($0, 0) }), grids: [Place().grid: .init(name: "", days: Dictionary(uniqueKeysWithValues: days.map { ($0, [0, 0, 0]) }))])
        }
        func plan(_ now: Date, _ price: @escaping (Int) -> Double, good: Bool = true, high: Bool = false) -> [Notice] {
            notices(forecast(price), place: Place(), good: good, high: high, limit: 3, now: now)
        }
        // Billigst i nat kl. 02-06: varslet skal komme kl. 20 aftenen før
        var n = plan(at(0, 12)) { (26..<30).contains($0) ? 0.5 : 2 }
        XCTAssertEqual(n.map(\.fire), [at(0, 20)]); XCTAssertEqual(n.first?.title, "Lad bilen i nat kl. 02–06")
        XCTAssertEqual(n.first?.body, "0,50 kr/kWh, i alt 22 kr for 44 kWh. Ugens billigste tidspunkt.")
        // Med en frist skal varslet og widgetten følge den, og en passeret frist må ikke tælle
        var due = Place(); due.deadline = at(2, 7)
        let week = forecast { (26..<30).contains($0) ? 1 : (98..<102).contains($0) ? 0.5 : 2 }  // billigst dag 4, næstbilligst i nat
        XCTAssertEqual(Snapshot(week, place: Place(), at: at(0, 12))!.best?.start, at(4, 2)); XCTAssertEqual(Snapshot(week, place: due, at: at(0, 12))!.best?.start, at(1, 2))
        XCTAssertEqual(Snapshot(week, place: due, at: at(2, 7))!.best?.start, at(4, 2))
        // Midnat til sidst er "24", og et helt døgn må ikke stå som "00–00"
        XCTAssertEqual([timeSpan(at(1, 0), at(2, 0)), timeSpan(at(1, 20), at(2, 0)), timeSpan(at(1, 23), at(2, 5)), timeSpan(at(1, 5), at(2, 5))].map { $0.replacingOccurrences(of: "\u{2060}", with: "") }, ["00–24", "20–24", "23–05", "05–05 (24 t)"])
        // Netselskab ud fra postnummer, når opslaget er nede
        XCTAssertEqual(nearbyGrids("3700"), ["5790000706686"]); XCTAssertEqual(nearbyGrids("2100"), ["5790000705689"])
        XCTAssert(nearbyGrids("8660").contains("5790000610099")); XCTAssert(nearbyGrids("4500").contains("5790000705184"))
        XCTAssertEqual(nearbyGrids("abc"), []); XCTAssertEqual(plainName("N1 (131)"), "N1"); XCTAssertEqual(plainName("TREFOR Øst (Bornholm)"), "TREFOR Øst (Bornholm)")
        // Widgettens streg skal stå ved den første prognose, og kun når der også er kendte priser før den
        struct K: Identifiable { let id: Int, known: Bool }
        func mark(_ k: [Bool]) -> Int? { firstForecast(k.enumerated().map { K(id: $0.offset, known: $0.element) }.prefix(7)) { $0.known } }
        XCTAssertEqual(mark([true, true, false, false]), 2); XCTAssertNil(mark([true, true])); XCTAssertNil(mark([false, false]))
        XCTAssertNil(mark(Array(repeating: true, count: 7) + [false]))
        // Skiftet 1. april: hver time får tariffen for sin egen dato, også i ugen med sommertid. Oversigten må ikke kunne vælte priserne
        let fixed = #""updated":"","areas":{},"fees":{"2027-03-27":0,"2027-03-28":0,"2027-03-31":0,"2027-04-01":0},"grids":{"g":{"name":"G","days":{"2027-03-27":[1,3,9],"2027-03-28":[1,3,9],"2027-03-31":[1,3,9],"2027-04-01":[1,2,4]}}}"#
        let shift = try! JSONDecoder().decode(Forecast.self, from: Data("{\(fixed),\"tariffs\":{\"winter\":5}}".utf8))
        XCTAssert(shift.tariffs.isEmpty)
        func local(_ m: Int, _ d: Int, _ h: Int) -> Double? {
            shift.addition(Place(grid: "g"), at: dk.date(from: DateComponents(year: 2027, month: m, day: d, hour: h))!).map { $0 / 1.25 }
        }
        XCTAssertEqual([local(3, 31, 18), local(3, 31, 23), local(4, 1, 0), local(4, 1, 12), local(4, 1, 18)], [9, 3, 1, 2, 4])
        XCTAssertEqual([local(3, 27, 5), local(3, 28, 1), local(3, 28, 3), local(3, 28, 6), local(3, 28, 17)], [1, 1, 1, 3, 9])
        let good = try! JSONDecoder().decode(Forecast.self, from: Data("{\(fixed),\"tariffs\":{\"winter\":{\"day\":\"\",\"rows\":[{\"n\":\"G\",\"g\":[\"g\"],\"p\":[1,2,3],\"avg\":2,\"note\":\"\"}]}}}".utf8))
        XCTAssertEqual(good.tariffs["winter"]?.rows.first?.p, [1, 2, 3])
        // Nettarif: de almindelige tider, og et netselskab med egne tider, hvor den lave først begynder kl. 3 (TREFOR)
        let usual = Forecast.Grid(name: "", days: ["d": [1, 2, 3]])
        XCTAssertEqual([0, 5, 6, 16, 17, 20, 21, 23].map { usual.tariff("d", $0) }, [1, 1, 2, 2, 3, 3, 2, 2]); XCTAssertNil(usual.tariff("x", 0))
        let own = try! JSONDecoder().decode(Forecast.Grid.self, from: Data(#"{"name":"T","days":{"d":[1,2,3],"e":[1,2,3]},"hours":{"d":[2,2,2,1,1,1,2,2,2,2,2,2,2,2,2,2,2,3,3,3,3,2,2,2]}}"#.utf8))
        XCTAssertEqual([0, 2, 3, 5, 6, 17, 21].map { own.tariff("d", $0) }, [2, 2, 1, 1, 2, 3, 2]); XCTAssertEqual(own.tariff("e", 0), 1)
        // Hele ugen skal stå under "Bedste periode hver dag", også med en frist, der ikke kan nås
        let all = Snapshot(week, place: Place(), at: at(0, 12))!.daily, some = Snapshot(week, place: due, at: at(0, 12))!
        XCTAssertEqual(some.daily.count, all.count); XCTAssert(all.count >= 6); XCTAssert(some.daily.contains { $0.start == some.best?.start }); XCTAssert(some.daily.contains { $0.start == at(4, 2) })
        var late = Place(); late.deadline = at(0, 14)
        XCTAssertNil(Snapshot(week, place: late, at: at(0, 12))!.best); XCTAssertEqual(Snapshot(week, place: late, at: at(0, 12))!.daily.count, all.count)
        n = notices(week, place: due, good: true, high: false, limit: 3, now: at(0, 12))
        XCTAssertEqual(n.map(\.fire), [at(0, 20)]); XCTAssert(n.first?.body.contains("Billigst, når bilen skal være klar") == true, n.first?.body ?? ""); print("RESULTAT fristvarsel: \(n.first?.body ?? "")")
        // Billigst midt på dagen: en time før. Dagen er kun forudsagt, og det skal stå der
        n = plan(at(0, 12)) { (84..<88).contains($0) ? 0.5 : 2 }
        XCTAssertEqual(n.map(\.fire), [at(3, 11)]); XCTAssertEqual(n.first?.title, "Lad bilen i dag kl. 12–16"); XCTAssert(n.first!.body.hasPrefix("Prognose: ca. 0,50 kr/kWh")); XCTAssert(n.first!.body.contains("Lavet 30/12"))
        // Begynder kl. 23 og kl. 08: begge ligger for sent eller tidligt til en time før
        XCTAssertEqual(noticeTime(at(1, 23)), at(1, 20)); XCTAssertEqual(noticeTime(at(1, 8)), at(0, 20)); XCTAssertEqual(noticeTime(at(1, 9)), at(1, 8)); XCTAssertEqual(noticeTime(at(1, 21)), at(1, 20))
        // Er de billigste timer i gang, kommer der intet varsel
        XCTAssertEqual(plan(at(0, 1).addingTimeInterval(60)) { (1..<5).contains($0) ? 0.5 : 2 }, [])
        // Dyrt kl. 07-09 og 17-20 i morgen: kun ét varsel, for det dyreste
        n = plan(at(0, 12), { (31..<33).contains($0) ? 3.2 : (41..<44).contains($0) ? 4 : 1 }, good: false, high: true)
        XCTAssertEqual(n.map(\.fire), [at(1, 16)]); XCTAssertEqual(n.first?.title, "Dyr strøm i dag kl. 17–20")
        XCTAssertEqual(n.first?.body, "Op til 4,00 kr/kWh. Vent med det, der kan vente.")
        // Under grænsen, slået fra, og alt dyrt
        XCTAssertEqual(plan(at(0, 12), { _ in 2.9 }, good: false, high: true), []); XCTAssertEqual(plan(at(0, 12), { _ in 4 }, good: false), [])
        XCTAssertEqual(Set(plan(at(0, 12), { _ in 4 }, good: false, high: true).map(\.id)).count, 6)
        // En prognose, der kun er lidt billigere end en kendt pris, er ikke værd at vente på. Uden elbil vises altid det billigste
        func wait(_ later: Double, kw: Double = 11) -> Snapshot {
            var p = Place(); p.kw = kw
            return Snapshot(forecast { (26..<30).contains($0) ? 1 : (98..<102).contains($0) ? later : 2 }, place: p, at: at(0, 12))!
        }
        XCTAssertEqual(wait(0.9).best?.start, at(1, 2)); XCTAssertEqual(wait(0.9).maybe?.start, at(4, 2))
        XCTAssertEqual(wait(0.8).best?.start, at(4, 2)); XCTAssertNil(wait(0.8).maybe); XCTAssertNil(wait(1.2).maybe)
        XCTAssertEqual(wait(0.9, kw: 0).best?.start, at(4, 2))
        // Kl. 00.43 og fire timer: 00.40-04.40, og prisen er 20 min. af time 0, hele time 1-3 og 40 min. af time 4
        let late43 = Snapshot(forecast { $0 < 4 ? 1 : $0 == 4 ? 1.3 : 3 }, place: Place(), at: at(0, 0).addingTimeInterval(43 * 60))!
        XCTAssertEqual(late43.best?.span.filter { $0.isNumber || $0 == "." || $0 == "–" }, "00.40–04.40"); XCTAssertEqual(late43.best!.price, 1.05, accuracy: 0.001)
        XCTAssertEqual(late43.best?.hour, at(0, 0)); XCTAssertEqual(late43.best!.end.timeIntervalSince(late43.best!.start), 4 * 3600)
        // Fristen kl. 04 kan ikke nås, når man først starter kl. 00.43
        var at4 = Place(); at4.deadline = at(0, 4)
        XCTAssertNil(Snapshot(forecast { _ in 1 }, place: at4, at: at(0, 0).addingTimeInterval(43 * 60))!.best); XCTAssertNotNil(Snapshot(forecast { _ in 1 }, place: at4, at: at(0, 0))!.best)
        // Samme ugedag om en uge må ikke kunne forveksles med i dag
        let sameDay = at(7, 3), now = at(0, 12)
        XCTAssert(dayNameLong(sameDay, from: now).hasPrefix("næste ")); XCTAssert(dayName(sameDay, from: now).contains("/")); XCTAssertEqual(dayName(now, from: now), "i dag")
        XCTAssertFalse(dayNameLong(at(3, 3), from: now).hasPrefix("næste ")); XCTAssertFalse(dayNameLong(at(-7, 3), from: now).hasPrefix("næste "))
        // Døgnets laveste pris skal være med, også når den lå før den første række
        var f = forecast { $0 < 2 ? 0.3 : 2 }
        let early = Array(f.areas["DK1"]!.rows.prefix(9)), rest = Array(f.areas["DK1"]!.rows.dropFirst(9))
        f = Forecast(updated: "", areas: ["DK1": .init(rows: rest, earlier: early.map { [$0[0], $0[1]] })], fees: f.fees, grids: f.grids)
        XCTAssertEqual(Snapshot(f, place: Place(), at: at(0, 12))!.low, 0.3, accuracy: 0.001)
        XCTAssertEqual(Snapshot(f, place: Place(), at: at(1, 12))!.low, 2, accuracy: 0.001)
        // Kl. 23-05 og 00-06 gør bilen klar til samme dag. Den billigste skal vinde, også når den begynder efter midnat
        var six = Place(); six.hours = 6
        let night = [1.33, 1.2, 1.06, 0.98, 0.93, 0.93, 0.95, 1.25]
        let day = Snapshot(forecast { (23..<31).contains($0) ? night[$0 - 23] : 1.3 }, place: six, at: at(0, 16))!.daily
        XCTAssertEqual(day.map(\.start).prefix(2), [at(0, 16), at(1, 0)]); XCTAssertEqual(day[1].span.filter(\.isNumber), "0006")
        print("RESULTAT varselplan: færdig")
    }

    /// Klokken nederst: slå varsler til, sig ja til meddelelser, og se et rigtigt varsel på telefonen
    func testBVarsler() {
        app.launchArguments = ["-demo", "-varsel-nu"]
        app.launch()
        let bell = app.buttons["varsler"].firstMatch
        XCTAssert(bell.waitForExistence(timeout: 120), "Ingen klokke")
        sleep(5); bell.tap()
        let good = app.switches["varsel-lad"].firstMatch
        XCTAssert(good.waitForExistence(timeout: 60)); sleep(2); shot("v1-fra")
        good.switches.firstMatch.exists ? good.switches.firstMatch.tap() : good.tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = board.alerts.buttons.element(boundBy: 1)
        if ok.waitForExistence(timeout: 40) { shot("v2-lov"); print("RESULTAT spørger om lov: \(ok.label)"); ok.tap() } else { print("RESULTAT spurgte ikke om lov") }
        sleep(4)
        let high = app.switches["varsel-dyr"].firstMatch
        high.switches.firstMatch.exists ? high.switches.firstMatch.tap() : high.tap()
        sleep(3); shot("v3-til")
        print("RESULTAT kontakter: \(good.value ?? "") \(high.value ?? "")")
        for e in app.descendants(matching: .any).matching(identifier: "naeste-varsel").allElementsBoundByIndex.prefix(3) { print("RESULTAT næste: \(e.label)") }
        app.buttons["Færdig"].firstMatch.tap(); sleep(2); shot("v4-forside")
        // Hent igen, så prøvevarslet bliver lagt forfra, og gå ud af appen, før det kommer
        app.terminate(); app.launch(); _ = bell.waitForExistence(timeout: 120); sleep(3)
        XCUIDevice.shared.press(.home)
        let banner = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Lad bilen' OR label CONTAINS[c] 'Dyr strøm'")).firstMatch
        var seen = banner.waitForExistence(timeout: 90)
        if !seen {  // nåede det at forsvinde igen, ligger det i oversigten, som trækkes ned oppefra
            board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).press(forDuration: 0.1, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)))
            seen = banner.waitForExistence(timeout: 20); print("RESULTAT kiggede i oversigten")
        }
        shot("v5-varsel"); print("RESULTAT varsel kom: \(seen) \(seen ? banner.label : "")")
        XCTAssert(seen, "Varslet kom ikke")
        // Slå fra igen
        app.activate(); sleep(3); bell.tap(); _ = good.waitForExistence(timeout: 60); sleep(2)
        good.switches.firstMatch.exists ? good.switches.firstMatch.tap() : good.tap()
        sleep(2); print("RESULTAT slået fra: \(good.value ?? "")"); shot("v6-fra-igen")
    }

    /// Forsiden med større tekst, som mange har slået til
    func test8Stor() {
        app.launchArguments = ["-demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"]
        app.launch()
        XCTAssert(app.buttons["frist"].firstMatch.waitForExistence(timeout: 120), "Ingen forside")
        sleep(5); shot("k1-stor")
        let unsure = app.buttons["usikkerhed"].firstMatch
        if unsure.exists { unsure.tap(); sleep(2); shot("k2-stor-usikkerhed") }
        app.buttons["frist"].firstMatch.tap(); sleep(3); shot("k2b-stor-frist"); app.buttons["frist-ok"].firstMatch.tap(); sleep(2)
        app.swipeUp(); sleep(3); shot("k3-stor-ned")
        // Ingen linjer må knække i "Hvor god er den?"
        app.terminate(); app.launchArguments += ["-om"]; app.launch()
        _ = app.staticTexts["Hvad påvirker prisen lige nu?"].firstMatch.waitForExistence(timeout: 120); sleep(15)
        let table = app.staticTexts["Så meget rammer den typisk ved siden af:"].firstMatch
        for _ in 0..<10 where !(table.exists && table.isHittable) { app.swipeUp(velocity: .slow); sleep(2) }
        app.swipeUp(velocity: .slow); sleep(3); shot("k4-stor-fejl")
    }

    /// "Om prognosen": rul ned gennem siden, og åbn undersiderne
    func test3Om() {
        continueAfterFailure = true
        app.launchArguments = ["-demo", "-om"]
        app.launch()
        XCTAssert(app.staticTexts["Hvad påvirker prisen lige nu?"].firstMatch.waitForExistence(timeout: 120), "Siden åbnede ikke")
        sleep(25); shot("c1-om")  // giv den langsomme Mac ro, ellers opgiver den billedet
        // Nyhederne øverst skal være de samme som på hjemmesiden
        for name in ["Vind i Danmark", "Kabler til udlandet", "Gas og CO₂", "Fransk atomkraft"] {
            let t = app.buttons.matching(identifier: "nyhed").matching(NSPredicate(format: "label CONTAINS %@", name))
            print("RESULTAT nyhed \(name): \(t.firstMatch.waitForExistence(timeout: 5) ? t.firstMatch.label : "MANGLER")")
            XCTAssertEqual(t.count, 1, "\(name) skal stå én gang")
        }
        // Et tryk folder teksten ud
        let cable = app.buttons.matching(identifier: "nyhed").matching(NSPredicate(format: "label CONTAINS 'Kabler til udlandet'")).firstMatch
        cable.tap(); sleep(2); shot("c1a-foldet-ud"); print("RESULTAT foldet ud: \(cable.label)"); XCTAssert(cable.label.contains("prognosen bedre"), "Foldede ikke ud")
        cable.tap(); sleep(2)
        let graph = app.descendants(matching: .any)["prognose-graf"].firstMatch
        for _ in 0..<5 where !(graph.exists && graph.isHittable) { app.swipeUp(velocity: .slow); sleep(2) }
        // Bladr til en tidligere prognose for samme døgn: først med pilen, så med en finger
        let days = app.descendants(matching: .any)["dage-foer"].firstMatch
        if days.waitForExistence(timeout: 10) {
            let first = days.label
            app.buttons["Tidligere prognose"].firstMatch.tap(); sleep(3)
            let second = days.label; shot("c1b-pil")
            app.descendants(matching: .any)["prognose-graf"].firstMatch.swipeRight(); sleep(3); shot("c1c-stryg")
            print("RESULTAT bladr: \(first) -> \(second) -> \(days.label)")
            XCTAssert(first != second && second != days.label, "Kunne ikke bladre")
        } else { XCTFail("Ingen tidligere prognoser") }
        app.swipeUp(); sleep(3); shot("c2-om")
        app.swipeUp(velocity: .slow); sleep(3); shot("c2b-vente")
        for (k, name) in ["Sådan bliver prisen forudsagt", "Det kan den ikke", "Kilder og licenser", "Privatlivspolitik", "Hjælp og kontakt"].enumerated() {
            let b = app.buttons[name].firstMatch
            // Rækker uden for skærmen findes ikke endnu, så der rulles først ned og derefter op
            for _ in 0..<4 where !(b.exists && b.isHittable) { app.swipeUp(velocity: .slow); sleep(2) }
            for _ in 0..<6 where !(b.exists && b.isHittable) { app.swipeDown(velocity: .slow); sleep(2) }
            XCTAssert(b.waitForExistence(timeout: 20), "Mangler " + name)
            b.tap(); sleep(4); shot("c\(k + 4)-side")
            app.navigationBars.buttons.firstMatch.tap(); sleep(3)
        }
        // Nettarifferne: eget selskab øverst, og skift mellem vinter og sommer
        let all = app.buttons["Nettariffer i hele landet"].firstMatch
        for _ in 0..<4 where !(all.exists && all.isHittable) { app.swipeUp(velocity: .slow); sleep(2) }
        for _ in 0..<6 where !(all.exists && all.isHittable) { app.swipeDown(velocity: .slow); sleep(2) }
        if all.exists {
            all.tap(); sleep(3); app.buttons["Vinter"].firstMatch.tap(); sleep(2); shot("i1-vinter")
            let own = app.descendants(matching: .any)["egen-tarif"].firstMatch, winter = own.label
            app.buttons["Sommer"].firstMatch.tap(); sleep(2); shot("i2-sommer")
            XCTAssert(own.exists && own.label != winter, own.label); print("RESULTAT nettarif: \(winter) | \(own.label)")
            app.navigationBars.buttons.firstMatch.tap(); sleep(3)
        } else { XCTFail("Mangler nettariffer") }
        let why = app.staticTexts["Hvorfor Ladetid?"].firstMatch
        for _ in 0..<4 where !why.exists { app.swipeUp(); sleep(2) }
        app.swipeUp(); sleep(3); shot("c9-hvorfor"); XCTAssert(why.exists, "Mangler Hvorfor Ladetid?")
        print("RESULTAT om: færdig")
    }

    /// Knappen nederst, der anbefaler appen til en ven. Simulatoren kan måske ikke sende beskeder, og så åbner delemenuen
    func test7Anbefal() {
        app.launchArguments = ["-demo"]
        app.launch()
        let b = app.descendants(matching: .any)["Anbefal Ladetid til en ven"].firstMatch
        XCTAssert(app.buttons["Widget"].firstMatch.waitForExistence(timeout: 120), "Forsiden åbnede ikke")
        app.swipeUp(velocity: .slow); sleep(5); shot("g0-dage")   // bedste periode hver dag, delt i kendt pris og prognose
        for _ in 0..<8 where !b.isHittable { app.swipeUp(); sleep(2) }
        sleep(5); shot("g1-bund")
        XCTAssert(b.isHittable, "Knappen kan ikke nås")
        b.tap(); sleep(20); shot("g2-anbefal")
        print("RESULTAT anbefal: knappen findes, vinduet er fotograferet")
    }
}
// Hele prøven køres før version 1.5 til App Store, 02.01.2027
