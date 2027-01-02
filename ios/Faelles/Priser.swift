// Henter prognosen og regner spotpriser om til det, man betaler i stikkontakten.
// Samme regnestykke som priceRows() i docs/index.html. Bruges af både appen og widgetten.
import Foundation

let WEB = URL(string: "https://lyngdal-lab.github.io/Ladetid/")!

// Grænser i kr/kWh for de fire symboler
let PRICE_LOW = 1.0, PRICE_HIGH = 2.0, PRICE_EXTREME = 3.4

/// Dansk kalender, så timer og dage passer, også når telefonen er i udlandet
let dk: Calendar = {
    var c = Calendar(identifier: .iso8601)
    c.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
    c.locale = Locale(identifier: "da_DK")
    return c
}()

/// docs/data.json, kun de dele appen bruger
struct Forecast: Decodable {
    /// days er dag: [lav, høj, spids]. hours er alle 24 timer og kommer kun, når netselskabet har andre tider end kl. 0-6 og 17-21
    struct Grid: Decodable {
        let name: String, days: [String: [Double]]
        var hours: [String: [Double]]?
        func tariff(_ day: String, _ h: Int) -> Double? {
            if let own = hours?[day], own.count == 24 { return own[h] }
            guard let d = days[day], d.count == 3 else { return nil }
            return d[h < 6 ? 0 : (17..<21).contains(h) ? 2 : 1]
        }
    }
    /// Alle netselskabers tarif om vinteren eller sommeren, billigst øverst: p er [lav, høj, spids] i øre/kWh med moms, g er numrene
    struct Overview: Decodable {
        struct Row: Decodable { let n: String, g: [String], p: [Double], note: String }
        let rows: [Row]
    }
    struct Area: Decodable {
        let rows: [[Double]]  // [tid, spot, lav, høj, kendt, lidt vind] uden moms
        var review: [Review] = []
        var active: [String] = []  // de kilder, modellen bruger lige nu
        var earlier: [[Double]] = []  // dagens timer før den første række: [tid, spot]
    }
    /// Et døgn, hvor de rigtige priser er kommet. rows findes kun for det nyeste: [tid, prognose, lav, høj, rigtig pris]
    /// earlier er de tidligere prognoser for samme døgn, nyeste først
    struct Review: Decodable { let d: String, issue: String, mae: Double, bias: Double, n: Int, hit: Int, rows: [[Double]]?, earlier: [Review]? }
    /// Tal bag "Hvad påvirker prisen lige nu?"
    struct Status: Decodable {
        struct Cable: Decodable { let name: String, mw: Double, normal: Double, since: String? }
        struct Wind: Decodable { let normal: Double, days: [WindDay] }
        var gas: Double?, co2: Double?, gas_day: String?, co2_day: String?, nuclear_out_gw: Double?, nuclear_day: String?
        var cables: [Cable]?, wind: Wind?
        /// Nyheder med færdig tekst fra forecast.py, så nye emner kan vises uden en opdatering af appen
        struct News: Decodable { let symbol: String, title: String, text: String, small: String; var short: String? }
        var news: [News]?
    }
    /// ["2026-12-27", 113]: vindens del af forbruget i procent
    struct WindDay: Decodable {
        let day: String, share: Double
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            day = try c.decode(String.self); share = try c.decode(Double.self)
        }
    }
    let updated: String
    let areas: [String: Area]
    let fees: [String: Double]
    let grids: [String: Grid]
    var status = Status()
    var tariffs: [String: Overview] = [:]  // "winter" og "summer"
}

// Priserne skal altid kunne læses. Bliver noget af det øvrige lavet om i data.json, mangler kun den del i appen
extension Forecast {
    enum Key: String, CodingKey { case updated, areas, fees, grids, status, tariffs }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        self.init(updated: try c.decode(String.self, forKey: .updated), areas: try c.decode([String: Area].self, forKey: .areas),
                  fees: try c.decode([String: Double].self, forKey: .fees), grids: try c.decode([String: Grid].self, forKey: .grids),
                  status: (try? c.decode(Status.self, forKey: .status)) ?? Status(),
                  tariffs: ((try? c.decode([String: Overview].self, forKey: .tariffs)) ?? [:]).filter { s in !s.value.rows.isEmpty && s.value.rows.allSatisfy { $0.p.count == 3 } })
    }
    /// Det, der skal lægges til spotprisen med moms i en bestemt time: afgifter, nettarif og tillæg. nil = ukendt dag
    func addition(_ place: Place, at t: Date) -> Double? {
        let d = dayKey(t), h = dk.component(.hour, from: t)
        guard let fee = fees[d], let tariff = grids[place.grid]?.tariff(d, h) else { return nil }
        return (fee + tariff) * 1.25 + place.supplement / 100
    }
}
extension Forecast.Status {
    enum Key: String, CodingKey { case gas, co2, gas_day, co2_day, nuclear_out_gw, nuclear_day, cables, wind, news }
    /// Hver nyhed læses for sig. Er én af dem lavet om, mangler kun den og ikke hele afsnittet
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func get<T: Decodable>(_ k: Key) -> T? { try? c.decode(T.self, forKey: k) }
        self.init(gas: get(.gas), co2: get(.co2), gas_day: get(.gas_day), co2_day: get(.co2_day), nuclear_out_gw: get(.nuclear_out_gw),
                  nuclear_day: get(.nuclear_day), cables: get(.cables), wind: get(.wind), news: get(.news))
    }
}
extension Forecast.Area {
    enum Key: String, CodingKey { case rows, review, learning, earlier }
    struct Learning: Decodable { let active: [String] }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        self.init(rows: try c.decode([[Double]].self, forKey: .rows), review: (try? c.decode([Forecast.Review].self, forKey: .review)) ?? [],
                  active: (try? c.decode(Learning.self, forKey: .learning).active) ?? [],
                  earlier: (try? c.decode([[Double]].self, forKey: .earlier)) ?? [])
    }
}

private let keyFormat: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = dk; f.timeZone = dk.timeZone; f.dateFormat = "yyyy-MM-dd"
    return f
}()
/// Datoen som i data.json: "2026-12-27", og tilbage igen
func dayKey(_ d: Date) -> String { keyFormat.string(from: d) }
func date(_ key: String) -> Date? { keyFormat.date(from: key) }

/// Et sted med de valg, prisen afhænger af. Gemmes i SavedPlaces, som både appen og widgetten læser
struct Place: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "Hjemme"
    var grid = "5790000610099"  // Dinel
    var hours = 4  // timer, bilen skal lade
    var supplement = 0.0  // elselskabets tillæg i øre/kWh
    var kw = 11.0  // bilens ladeeffekt. 0 = ingen elbil
    var hasCar: Bool { kw > 0 }

    /// "Færdig senest". Ligger her, så forsiden, widgetten, varslerne og uret regner med den samme frist. nil = når som helst i ugen.
    /// En frist, der er passeret, tæller ikke. Så går alle selv tilbage til ugens billigste tidspunkt
    var deadline: Date?
    func deadline(at now: Date) -> Date? { deadline.flatMap { $0 > now ? $0 : nil } }

    // Bilens batteri. Valgfrit, og nil hos alle, der ikke har skrevet det ind.
    // Spørgsmålstegnene skal blive stående. Uden dem kan telefonen ikke læse steder, der er gemt af en ældre udgave
    var battery: Double?  // kWh
    var car: String?  // navnet på bilen, hvis batteriet er valgt i billisten
    var from: Double?, to: Double?  // batteriet nu og målet, i procent
    var fromSet: Bool?  // har man selv sat "nu"? Ellers er tallet appens gæt
    static let batteryRange = 10.0...200
    /// Så stor en del af strømmen fra stikket når ned i batteriet. Et skøn: 10 % går tabt
    static let efficiency = 0.9
    var hasBattery: Bool { hasCar && battery != nil && from != nil && to != nil }
    /// Strømmen fra stikket for at komme fra "nu" til målet. nil = batteriet er ikke skrevet ind
    private var need: Double? { hasBattery ? battery! * max(0, to! - from!) / 100 / Self.efficiency : nil }
    /// Strømmen til en opladning, som prisen skal regnes af
    var kwh: Double { let full = Double(hours) * kw; return min(need ?? full, full) }
    /// Så længe lader bilen, når man har valgt procent: "3 t. 30 min." nil = der er ikke valgt procent
    var duration: String? {
        guard hasBattery else { return nil }
        let m = Int((kwh / kw * 12).rounded()) * 5  // hele fem minutter. Mere præcist er det ikke
        return m < 60 ? "\(m) min." : "\(m / 60) t." + (m % 60 == 0 ? "" : " \(m % 60) min.")
    }
    /// Et stort batteri og en langsom lader kan tage det meste af et døgn
    var maxHours: Int { hasBattery ? 24 : 12 }

    /// Batteriet er ændret: ladetimerne følger med. Op til 9 minutter over en hel time giver ikke en time mere
    mutating func charge(from a: Double, to b: Double) {
        from = a; to = b
        if let need { hours = min(maxHours, max(1, Int((need / kw - 0.15).rounded(.up)))) }
    }
    /// Ladetimerne er ændret med minus eller plus: målet på batteriet følger med, dog højst til 100 %
    mutating func charge(hours n: Int) {
        hours = min(maxHours, max(1, n))
        if hasBattery { to = min(100, (from! + percent(hours)).rounded()) }
    }
    /// Kaldes, når stedet bliver gemt. old = stedet, som det var før
    mutating func fitBattery(old: Place?) {
        if let b = battery, !Self.batteryRange.contains(b) { battery = nil }
        guard battery != nil else { from = nil; to = nil; car = nil; hours = min(hours, 12); return }
        guard hasCar else { hours = min(hours, 12); return }
        if from == nil || to == nil {  // første gang: op til 80 %, og så mange timer, som der stod i forvejen
            charge(from: max(0, (80 - percent(hours)).rounded(.up)), to: 80)
        } else if old?.battery != battery || old?.kw != kw {
            charge(from: from!, to: to!)
        }
    }
    /// Så mange procent får batteriet på n timer
    private func percent(_ n: Int) -> Double { Double(n) * kw * Self.efficiency / battery! * 100 }

    // Netselskaber øst for Storebælt: Cerius, Radius, Elektrus, TREFOR Øst og Zeanet. Resten ligger vest for.
    static let east: Set = ["5790000705184", "5790000705689", "5790000836239", "5790000706686", "5790001089375"]
    var area: String { Self.east.contains(grid) ? "DK2" : "DK1" }
}

struct Hour: Identifiable {
    let start: Date
    let price: Double  // kr/kWh, alt inkl.
    let lo: Double, hi: Double  // usikkerheden. Det samme som prisen, når den er kendt
    let known: Bool  // false = prognose
    let risk: Bool  // prognosen er høj, og der er udsigt til lidt vind. Så kan prisen komme over 4 kr
    var id: Date { start }
    var hour: Int { dk.component(.hour, from: start) }
}

/// Den første prognose efter de kendte priser. nil, hvis alt er kendt, eller alt er prognose. Dér står den stiplede streg i widgetten
func firstForecast<T: Identifiable>(_ list: ArraySlice<T>, _ known: (T) -> Bool) -> T.ID? {
    guard let i = list.firstIndex(where: { !known($0) }), i > list.startIndex else { return nil }
    return list[i].id
}

/// Tre timer samlet, til visningen "Døgn"
struct Block: Identifiable {
    let start: Date, end: Date, price: Double, known: Bool
    var id: Date { start }
}

struct Day: Identifiable {
    let start: Date
    let price: Double  // gennemsnit af dagens (resterende) timer
    let low: Double, high: Double  // dagens billigste og dyreste (resterende) time
    let known: Bool
    let risk: Bool  // mindst én time med risiko for over 4 kr
    var id: Date { start }
}

/// Det billigste sammenhængende tidsrum at lade i
struct Window {
    let start: Date, end: Date, price: Double, lo: Double, hi: Double, known: Bool
}

/// Alt, hvad widgetten og appen viser på et bestemt tidspunkt
struct Snapshot {
    let place: Place
    let date: Date
    let hours: [Hour]  // fra nu og frem
    let blocks: [Block]  // det næste døgn, tre timer ad gangen
    let days: [Day]
    let best: Window?  // rådet: det billigste, hvis det er værd at vente på
    let maybe: Window?  // en prognose, der er lidt billigere end rådet, men ikke nok til at vente på
    /// Så meget billigere end den bedste kendte pris skal en prognose være, før rådet er at vente. Samme tal som WAIT_GAIN på hjemmesiden
    static let waitGain = 0.15
    let bestKnown: Window?  // billigst af dem, hvor alle timer har en kendt pris
    let daily: [Window]  // den billigste periode for hver dag, bilen skal være klar til
    let high: Double, low: Double  // dagens dyreste og billigste time
    var now: Double { hours.first?.price ?? 0 }

    /// Sammenhængende timer med risiko for meget høje priser, som pladser i hours
    var riskBlocks: [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for (i, h) in hours.enumerated() where h.risk {
            if let last = out.last, last.upperBound == i - 1 { out[out.count - 1] = last.lowerBound...i } else { out.append(i...i) }
        }
        return out
    }

    /// Rådet følger stedets ladetimer og frist
    init?(_ f: Forecast, place: Place, at date: Date) {
        let deadline = place.deadline(at: date)
        guard let rows = f.areas[place.area]?.rows else { return nil }
        let all: [Hour] = rows.compactMap { r in
            let t = Date(timeIntervalSince1970: r[0])
            guard let add = f.addition(place, at: t) else { return nil }
            let known = r[4] == 1
            func total(_ spot: Double) -> Double {
                let v = spot * 1.25 + add
                return known ? v : max(0, v)  // en prognose viser aldrig under 0 kr
            }
            let price = total(r[1])
            // Samme regel som WARN_PRICE på hjemmesiden
            let risk = !known && r.count > 5 && r[5] == 1 && price >= PRICE_EXTREME
            return Hour(start: t, price: price, lo: total(r[2]), hi: total(r[3]), known: known, risk: risk)
        }
        let ahead = all.filter { $0.start.addingTimeInterval(3600) > date }
        guard let first = ahead.first else { return nil }
        self.place = place; self.date = date; hours = ahead

        blocks = stride(from: 0, to: min(21, ahead.count - 2), by: 3).map { i in
            let b = ahead[i..<i + 3]
            return Block(start: b.first!.start, end: b.last!.start.addingTimeInterval(3600),
                         price: b.map(\.price).reduce(0, +) / 3, known: b.allSatisfy(\.known))
        }
        days = Dictionary(grouping: ahead) { dk.startOfDay(for: $0.start) }
            .map { d, h in
                let p = h.map(\.price)
                return Day(start: d, price: p.reduce(0, +) / Double(p.count), low: p.min()!, high: p.max()!, known: h.allSatisfy(\.known), risk: h.contains(where: \.risk))
            }
            .sorted { $0.start < $1.start }
        // Hele døgnet, også de timer, der var gået, da prognosen blev lavet
        let passed = (f.areas[place.area]?.earlier ?? []).filter { $0.count > 1 }.compactMap { r -> (Date, Double)? in
            let t = Date(timeIntervalSince1970: r[0])
            return f.addition(place, at: t).map { (t, r[1] * 1.25 + $0) }
        }
        let today = (passed + all.map { ($0.start, $0.price) }).filter { dk.isDate($0.0, inSameDayAs: first.start) }.map(\.1)
        high = today.max()!; low = today.min()!

        let n = max(1, place.hours)
        // Alle perioder på n timer i træk
        let week = (0..<max(0, ahead.count - n + 1)).compactMap { i -> Window? in
            let w = ahead[i..<i + n]
            func mean(_ k: KeyPath<Hour, Double>) -> Double { w.map { $0[keyPath: k] }.reduce(0, +) / Double(n) }
            // Starter man midt i en time, slutter man også midt i en time: kl. 00.40 og 9 timer frem er kl. 09.40.
            // Den del af den første time, der er gået, lægges til i den anden ende, og prisen følger med
            let gone = (date.timeIntervalSince(first.start) / 300).rounded(.down) * 300  // hele fem minutter
            if i == 0, gone > 0 {
                guard n < ahead.count else { return nil }
                let next = ahead[n], part = gone / 3600
                func mix(_ k: KeyPath<Hour, Double>) -> Double { mean(k) + (next[keyPath: k] - first[keyPath: k]) * part / Double(n) }
                return Window(start: first.start.addingTimeInterval(gone), end: next.start.addingTimeInterval(gone),
                              price: mix(\.price), lo: mix(\.lo), hi: mix(\.hi), known: w.allSatisfy(\.known) && next.known)
            }
            return Window(start: w.first!.start, end: w.last!.start.addingTimeInterval(3600),
                          price: mean(\.price), lo: mean(\.lo), hi: mean(\.hi), known: w.allSatisfy(\.known))
        }
        let windows = week.filter { deadline == nil || $0.end <= deadline! }
        let lowest = windows.min { $0.price < $1.price }
        bestKnown = windows.filter(\.known).min { $0.price < $1.price }
        // En prognose kan tage fejl. Er den kun lidt billigere, er en kendt pris det bedste råd. Gælder kun bilen:
        // uden elbil står der "Billigste tidspunkt", og så skal det også være det
        if place.hasCar, let k = bestKnown, let l = lowest, !l.known, l.price > k.price - Self.waitGain * abs(k.price) {
            best = k; maybe = l
        } else {
            best = lowest; maybe = nil
        }
        // En periode hører til den dag, den slutter. Så kan kl. 23-05 og kl. 00-06 sammenlignes, for de gør bilen klar til den samme dag
        // Hele ugen er altid med. Fristen styrer kun rådet, og på rådets egen dag står rådet
        let advice = best
        daily = Dictionary(grouping: week) { dk.startOfDay(for: $0.ready) }
            .compactMap { day, all in
                if let b = advice, dk.isDate(b.ready, inSameDayAs: day) { return b }
                return all.min { $0.price < $1.price }
            }
            .sorted { $0.start < $1.start }
    }
}

/// Henter prognosen. Uden net bruges den seneste, der blev hentet.
enum Store {
    static var file: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "data.json") }

    /// Den seneste prognose, der blev hentet
    static var saved: Forecast? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Forecast.self, from: $0) } }

    /// Den seneste prognose på telefonen, ellers opdigtede priser. Kun til eksemplet i listen over widgets.
    static var example: Forecast {
        if let f = saved { return f }
        let start = dk.startOfDay(for: .now)
        let rows = (0..<168).map { i -> [Double] in
            let p = 0.75 + 0.45 * sin(Double(i - 11) * .pi / 6) * (i % 24 < 6 ? 1.2 : 0.7) - (i / 24 == 3 ? 0.4 : 0)
            return [start.addingTimeInterval(Double(i) * 3600).timeIntervalSince1970, p, p, p, i < 48 ? 1 : 0, 0]
        }
        let days = (0..<9).map { dayKey(start.addingTimeInterval(Double($0) * 86400)) }
        return Forecast(updated: "", areas: ["DK1": .init(rows: rows), "DK2": .init(rows: rows)],
                        fees: Dictionary(uniqueKeysWithValues: days.map { ($0, 0.12) }),
                        grids: [Place().grid: .init(name: "Dinel", days: Dictionary(uniqueKeysWithValues: days.map { ($0, [0.08, 0.13, 0.36]) }))])
    }

    static func load() async -> Forecast? {
        var q = URLRequest(url: WEB.appending(path: "data.json"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        q.setValue("Ladetid iPhone", forHTTPHeaderField: "User-Agent")
        if let (d, _) = try? await URLSession.shared.data(for: q), let f = try? JSONDecoder().decode(Forecast.self, from: d) {
            try? d.write(to: file)
            return f
        }
        return saved
    }
}

// Tekster
func kr(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "da_DK"))) }
func two(_ h: Int) -> String { String(format: "%02d", h) }
/// "07" eller "07.40"
func clock(_ d: Date) -> String {
    let m = dk.component(.minute, from: d)
    return two(dk.component(.hour, from: d)) + (m == 0 ? "" : ".\(two(m))")
}

/// Er det samme ugedag som i dag, men senere? Så er "fredag" ikke nok
private func nextWeek(_ d: Date, _ now: Date) -> Bool { d > now && !dk.isDate(d, inSameDayAs: now) && dk.component(.weekday, from: d) == dk.component(.weekday, from: now) }

/// "i dag", "i morgen", "man." eller, om en uge, "fre. 8/1"
func dayName(_ d: Date, from now: Date, short: Bool = false) -> String {
    if dk.isDate(d, inSameDayAs: now) { return "i dag" }
    if !short, dk.isDate(d, inSameDayAs: now.addingTimeInterval(86400)) { return "i morgen" }
    let name = ["søn.", "man.", "tir.", "ons.", "tor.", "fre.", "lør."][dk.component(.weekday, from: d) - 1]
    return !short && nextWeek(d, now) ? "\(name) \(dk.component(.day, from: d))/\(dk.component(.month, from: d))" : name
}

/// "i dag", "i morgen", "mandag" eller, om en uge, "næste fredag"
func dayNameLong(_ d: Date, from now: Date) -> String {
    let s = dayName(d, from: now)
    if s.hasPrefix("i ") { return s }
    return (nextWeek(d, now) ? "næste " : "") + ["søndag", "mandag", "tirsdag", "onsdag", "torsdag", "fredag", "lørdag"][dk.component(.weekday, from: d) - 1]
}

extension Window {
    /// Den dag, bilen er klar til. Slutter perioden ved midnat, er det dagen før
    var ready: Date { end.addingTimeInterval(-1) }
    /// Den hele time, perioden begynder i. Til grafen, som har én plads pr. time
    var hour: Date { dk.dateInterval(of: .hour, for: start)!.start }
    /// "13–17", eller "00.40–09.40", når man starter nu. De usynlige tegn om stregen sørger for, at tidsrummet ikke bliver delt på to linjer
    var span: String { timeSpan(start, end) }
}
/// Midnat til sidst skrives "24", så "00–24" er hele døgnet. Lades der et helt døgn fra et andet tidspunkt, står det til sidst: "05–05 (24 t)"
func timeSpan(_ start: Date, _ end: Date) -> String {
    let to = clock(end), whole = end.timeIntervalSince(start) >= 86000
    return "\(clock(start))\u{2060}–\u{2060}\(to == "00" ? "24" : to)" + (whole && to != "00" ? " (24 t)" : "")
}

extension String {
    /// Stort begyndelsesbogstav: "i dag" bliver til "I dag"
    var capFirst: String { prefix(1).uppercased() + dropFirst() }
}
