// "Om prognosen": ramte den i går, hvor god er den normalt, hvad påvirker prisen, og hvor kommer tallene fra.
// Teksterne er en kortere udgave af "Bag om prognosen" i docs/index.html.
import Charts
import SwiftUI

/// Gennemsnitlig fejl 1-7 dage frem i kr/kWh fra en test på 20 x 28 døgn med de 51 vejrudsigter (runde 18). Ret dem her og i docs/index.html, hvis modellen testes igen
let TYPICAL_ERRORS = ["DK1": [0.15, 0.18, 0.20, 0.22, 0.25, 0.27, 0.27], "DK2": [0.17, 0.20, 0.21, 0.24, 0.26, 0.28, 0.28]]
func typicalError(_ area: String) -> [Double] { TYPICAL_ERRORS[area] ?? TYPICAL_ERRORS["DK1"]! }

struct About: View {
    let forecast: Forecast, place: Place, now: Date
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let area = forecast.areas[place.area]
        NavigationStack {
            List {
                Section("Hvad påvirker prisen lige nu?") { Drivers(status: forecast.status, active: area?.active ?? [], now: now) }
                Section { ReviewView(forecast: forecast, place: place, now: now, reviews: area?.review ?? []) } header: { Text("Ramte prognosen?") }
                Section { Waiting(area: place.area) } header: { Text("Kan det betale sig at vente?") } footer: {
                    Text("Testet på priser fra juni 2025 til december 2026 i \(place.area == "DK2" ? "Østdanmark" : "Vestdanmark"), med dagens afgifter. Fire timer med 11 kW.")
                }
                Section {
                    Text("Så meget rammer den typisk ved siden af:").listRowSeparator(.hidden)
                    VStack(spacing: 8) {
                        ForEach(Array(typicalError(place.area).enumerated()), id: \.offset) { i, v in
                            HStack(spacing: 10) {
                                Text("\(i + 1). dag").foregroundStyle(.secondary).fixedSize().frame(minWidth: 52, alignment: .leading)
                                GeometryReader { g in Capsule().fill(.green.gradient).frame(width: g.size.width * v / 0.28) }.frame(height: 7)
                                Text("\(Int((v * 100).rounded())) øre").fixedSize().frame(minWidth: 56, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .font(.subheadline).monospacedDigit().padding(.vertical, 4)
                } header: { Text("Hvor god er den?") } footer: {
                    Text("Gennemsnit fra en test med den nuværende model i \(place.area == "DK2" ? "Østdanmark" : "Vestdanmark") fra juni 2025 til december 2026, pr. kWh med moms. Målet er, at den rigtige pris ligger inden for usikkerheden 8 ud af 10 gange.")
                }
                Section {
                    if !forecast.tariffs.isEmpty { NavigationLink("Nettariffer i hele landet") { Tariffs(overview: forecast.tariffs, own: place.grid, now: now) } }
                    NavigationLink("Sådan bliver prisen forudsagt") { Reading(title: "Sådan virker det", parts: HOW) }
                    NavigationLink("Det kan den ikke") { Reading(title: "Det kan den ikke", parts: LIMITS) }
                    NavigationLink("Kilder og licenser") { Sources() }
                }
                Section {
                    // Apple kræver, at privatlivspolitikken kan findes inde i appen
                    NavigationLink("Privatlivspolitik") { Reading(title: "Privatlivspolitik", parts: PRIVACY) }
                    NavigationLink("Hjælp og kontakt") { Reading(title: "Hjælp og kontakt", parts: HELP) }
                }
                Section("Hvorfor Ladetid?") {
                    ForEach(WHY, id: \.self) { Text($0).listRowSeparator(.hidden) }
                    Text((try? AttributedString(markdown: "Savner du noget, eller har du fundet en fejl? Skriv endelig til \(MAIL).")) ?? "")
                }
                Section {
                    EmptyView()
                } footer: {
                    Text("Ladetid er et privat hobbyprojekt. Prognosen er et bud og kan ramme helt forkert, og også de kendte priser og tariffer kan indeholde fejl. Din regning fra elselskabet er den, der gælder. Du bruger appen på eget ansvar.")
                }
            }
            .navigationTitle("Om prognosen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Færdig") { dismiss() } } }
            .monospacedDigit()
        }
        .preferredColorScheme(.dark)
    }
}

/// Hvad 44 kWh kostede i snit i testen (billigst.py på grenen lab): ugens dyreste timer, morgendagens billigste og Ladetids råd for ugen.
/// Derefter hvor tit det blev billigere at vente. Ret dem her og i docs/index.html, hvis modellen testes igen
let WAITING = ["DK1": (worst: 128, known: 37, advice: 26, won: "5 ud af 6"), "DK2": (worst: 144, known: 40, advice: 29, won: "7 ud af 8")]

struct Waiting: View {
    let area: String
    var body: some View {
        let w = WAITING[area] ?? WAITING["DK1"]!
        Text("Så meget kostede 44 kWh i gennemsnit i vores test:").listRowSeparator(.hidden)
        VStack(spacing: 12) {
            line("Ugens dyreste timer", w.worst, w.worst, .orange)
            line("Morgendagens billigste timer", w.known, w.worst, .yellow)
            line("Ladetids råd for ugen", w.advice, w.worst, .green)
        }
        .padding(.vertical, 4).listRowSeparator(.hidden)
        Text("Når Ladetid sagde \u{201D}vent\u{201D}, blev det billigere \(w.won) gange. De øvrige gange blev det i gennemsnit 7 kr. dyrere end at lade i morgen.")
    }
    func line(_ title: String, _ value: Int, _ most: Int, _ color: Color) -> some View {
        VStack(spacing: 5) {
            HStack { Text(title); Spacer(); Text("\(value) kr.").fontWeight(.semibold) }.font(.subheadline)
            GeometryReader { g in Capsule().fill(color.gradient).frame(width: g.size.width * Double(value) / Double(most)) }.frame(height: 7)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "27. december"
func longDate(_ d: Date) -> String {
    d.formatted(Date.FormatStyle(locale: Locale(identifier: "da_DK"), timeZone: dk.timeZone).day().month(.wide))
}

/// "1. jan."
func shortDate(_ d: Date) -> String {
    "\(dk.component(.day, from: d)). " + ["jan.", "feb.", "mar.", "apr.", "maj", "jun.", "jul.", "aug.", "sep.", "okt.", "nov.", "dec."][dk.component(.month, from: d) - 1]
}

/// Fejlen for hvert af de seneste døgn. Farverne følger samme grænser som dommen over prisen
struct History: View {
    let reviews: [Forecast.Review], typical: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Døgn for døgn, øre/kWh ved siden af").font(.subheadline.weight(.semibold))
            Chart(reviews, id: \.d) { r in
                BarMark(x: .value("Døgn", label(r)), y: .value("Øre", r.mae * 100), width: .ratio(0.7))
                    .foregroundStyle(r.mae <= typical * 1.25 ? Color.green : r.mae <= typical * 2 ? .yellow : .orange)
                    .cornerRadius(3)
                    .annotation(position: .top, spacing: 2) { Text("\(Int((r.mae * 100).rounded()))").font(.caption2) }
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { v in if v.index % 2 == (reviews.count - 1) % 2 { AxisValueLabel { Text(v.as(String.self) ?? "").fixedSize() } } } }
            .frame(height: 130)
            .accessibilityIdentifier("traef-historik")
        }
        .padding(.vertical, 4)
    }
    /// "2/1"
    func label(_ r: Forecast.Review) -> String {
        let p = r.d.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? "\(p[2])/\(p[1])" : r.d
    }
}

/// Det nyeste døgn, hvor de rigtige priser er kommet, og de seneste døgn før det
struct ReviewView: View {
    let forecast: Forecast, place: Place, now: Date
    let reviews: [Forecast.Review]
    struct Row: Identifiable { let id: Date, guess: Double, lo: Double, hi: Double, real: Double }
    /// Dagen, den viste prognose blev lavet. Tom = den nyeste
    @State var issue = ""

    var body: some View {
        if let newest = reviews.last, let day = date(newest.d), newest.rows != nil {
            // Alle prognoser for samme døgn, den ældste først, så man bladrer frem i tiden mod højre
            let all = ((newest.earlier ?? []).reversed() + [newest]).filter { $0.rows != nil }
            let r = all.first { $0.issue == issue } ?? newest
            let every = all.flatMap(rows)  // samme akse for alle, så grafen ikke hopper
            let low = min(0, every.map { min($0.lo, $0.real) }.min() ?? 0), high = max(0.5, (every.map { max($0.hi, $0.real) }.max() ?? 1) * 1.05)
            let share = Double(r.hit) / Double(max(1, r.n))
            // Dommen ser både på fejlen, målt mod det typiske så langt frem, og på, om timerne lå inden for usikkerheden. 2 dage før er det første døgn med prognose
            let typical = typicalError(place.area)[max(0, min(6, daysBefore(r) - 2))]
            let score = timing(rows(r))
            let good = share >= 0.8 && r.mae <= typical * 1.25, fair = share >= 0.5 && r.mae <= typical * 2
            VStack(alignment: .leading, spacing: 3) {
                // Appen skal først og fremmest finde tidspunktet, så det får sin egen dom
                verdict("Tidspunktet", score.extra <= 5, score.extra <= 15)
                verdict("Prisen", good, fair)
                Text("\(dayNameLong(day, from: now).capFirst) \(longDate(day))" + (date(r.issue).map { ", forudsagt \(longDate($0))" } ?? "")).font(.subheadline).foregroundStyle(.secondary)
            }
            .listRowSeparator(.hidden)
            if all.count > 1, let k = all.firstIndex(where: { $0.issue == r.issue }) {
                HStack {
                    arrow("chevron.left", "Tidligere prognose", k > 0 ? all[k - 1].issue : nil)
                    Spacer()
                    VStack(spacing: 5) {
                        Text("\(daysBefore(r)) dage før").font(.headline).monospacedDigit()
                        HStack(spacing: 6) { ForEach(all, id: \.issue) { z in Circle().fill(.white.opacity(z.issue == r.issue ? 1 : 0.3)).frame(width: 6, height: 6) } }.accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("dage-foer")
                    Spacer()
                    arrow("chevron.right", "Senere prognose", k < all.count - 1 ? all[k + 1].issue : nil)
                }
                .listRowSeparator(.hidden)
            }
            // Stryg hen over grafen for at se, hvad vi troede på de andre dage
            TabView(selection: Binding(get: { r.issue }, set: { issue = $0 })) {
                ForEach(all, id: \.issue) { z in chart(rows(z), low, high).padding(.top, 6).padding(.horizontal, 2).tag(z.issue) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never)).frame(height: 180)
            .accessibilityIdentifier("prognose-graf")
            .listRowSeparator(.hidden)
            HStack(spacing: 16) {
                key(.white, "Rigtig pris"); key(.green, "Prognose"); key(.green.opacity(0.3), "Usikkerhed")
            }
            .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Text(score.extra < 1 ? "Den fandt døgnets \(score.n) billigste timer." : "De \(score.n) timer, den valgte, kostede \(score.extra) øre/kWh mere end døgnets billigste.")
                Text("Prisen var i snit \(Int((r.mae * 100).rounded())) øre/kWh ved siden af" + (abs(r.bias) >= 0.05 ? ", mest for \(r.bias > 0 ? "høj" : "lav")" : "") + ". For de \(score.n) billigste timer var det \(score.low) øre og for de \(score.n) dyreste \(score.high) øre.")
            }
            // Ét samlet tal og en søjle pr. døgn, også for de dårlige dage
            if reviews.count >= 3 {
                let mean = reviews.map(\.mae).reduce(0, +) / Double(reviews.count), hit = reviews.map(\.hit).reduce(0, +), n = max(1, reviews.map(\.n).reduce(0, +))
                Text("Over de seneste \(reviews.count) døgn: \(Int((mean * 100).rounded())) øre/kWh i snit, og \(Int((Double(hit) / Double(n) * 100).rounded())) % af timerne lå inden for usikkerheden. Målt på prognoser lavet to dage før.")
                    .font(.subheadline).foregroundStyle(.secondary).listRowSeparator(.hidden)
                History(reviews: reviews, typical: typicalError(place.area)[0])
            }
        } else {
            Text("Den første måling kommer, når de rigtige priser for et døgn med prognose bliver offentliggjort.")
        }
    }
    func verdict(_ what: String, _ good: Bool, _ fair: Bool) -> some View {
        Label("\(what) ramte \(good ? "godt" : fair ? "nogenlunde" : "ved siden af")", systemImage: good ? "checkmark.circle.fill" : fair ? "circle.lefthalf.filled" : "xmark.circle.fill")
            .labelStyle(Tight()).font(.title3.weight(.semibold)).foregroundStyle(good ? .green : fair ? .yellow : .orange)
    }
    /// Hvor godt fandt prognosen de billigste timer i træk? extra = øre/kWh mere end de billigste. low og high = fejlen i de billigste og dyreste timer
    func timing(_ h: [Row]) -> (n: Int, extra: Int, low: Int, high: Int) {
        let n = min(max(1, place.hours), max(1, h.count - 1))
        guard h.count > n else { return (n, 0, 0, 0) }
        func mean(_ i: Int, _ k: KeyPath<Row, Double>) -> Double { h[i..<i + n].map { $0[keyPath: k] }.reduce(0, +) / Double(n) }
        let starts = 0...(h.count - n), chosen = starts.min { mean($0, \.guess) < mean($1, \.guess) }!
        let sorted = h.sorted { $0.real < $1.real }
        func miss(_ x: some Sequence<Row>) -> Int { Int((x.map { abs($0.guess - $0.real) }.reduce(0, +) / Double(n) * 100).rounded()) }
        return (n, Int(((mean(chosen, \.real) - starts.map { mean($0, \.real) }.min()!) * 100).rounded()), miss(sorted.prefix(n)), miss(sorted.suffix(n)))
    }
    /// Priserne time for time med tarif og afgifter
    func rows(_ r: Forecast.Review) -> [Row] {
        (r.rows ?? []).filter { $0.count >= 5 }.map { x in
            let t = Date(timeIntervalSince1970: x[0])
            // Er dagens tarif ikke med længere, bruges tariffen lige nu
            let add = forecast.addition(place, at: t) ?? forecast.addition(place, at: now) ?? 0
            return Row(id: t, guess: x[1] * 1.25 + add, lo: x[2] * 1.25 + add, hi: x[3] * 1.25 + add, real: x[4] * 1.25 + add)
        }
    }
    func daysBefore(_ r: Forecast.Review) -> Int {
        guard let a = date(r.issue), let b = date(r.d) else { return 0 }
        return dk.dateComponents([.day], from: a, to: b).day ?? 0
    }
    func arrow(_ symbol: String, _ label: String, _ target: String?) -> some View {
        Button { withAnimation { issue = target ?? issue } } label: { Image(systemName: symbol).frame(width: 44, height: 44) }
            .buttonStyle(.borderless).disabled(target == nil).accessibilityLabel(label)
    }
    func chart(_ rows: [Row], _ low: Double, _ high: Double) -> some View {
        Chart(rows) { h in
            AreaMark(x: .value("Tid", h.id), yStart: .value("Lav", h.lo), yEnd: .value("Høj", h.hi)).foregroundStyle(.green.opacity(0.22))
            LineMark(x: .value("Tid", h.id), y: .value("Pris", h.guess), series: .value("Serie", "Prognose"))
                .foregroundStyle(.green).lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
            LineMark(x: .value("Tid", h.id), y: .value("Pris", h.real), series: .value("Serie", "Rigtig pris"))
                .foregroundStyle(.white).lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartXAxis {
            AxisMarks(values: rows.map(\.id).filter { dk.component(.hour, from: $0) % 6 == 0 }) { v in
                AxisGridLine()
                AxisValueLabel(anchor: .topLeading) { if let d = v.as(Date.self) { Text(two(dk.component(.hour, from: d))) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let p = v.as(Double.self) { Text(kr(p)) } }
            }
        }
        .chartYScale(domain: low...high)
        .accessibilityLabel("Prognosen og den rigtige pris time for time")
    }
    func key(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 14, height: 5); Text(t) }
    }
}

/// Vind, kabler, gas og fransk atomkraft med tallets alder, og om prognosen bruger det. Mangler en kilde, vises den ikke
struct Drivers: View {
    let status: Forecast.Status, active: [String], now: Date

    var body: some View {
        if let w = status.wind {
            let days = w.days.filter { $0.day >= dayKey(now) }
            if let first = days.first, let most = days.max(by: { $0.share < $1.share }), let least = days.min(by: { $0.share < $1.share }) {
                row("wind", "Vind i Danmark", "\(n(first.share)) % \(name(first))", "Ventes at dække \(n(first.share)) % af forbruget \(name(first))" + (days.count > 1 ? " og \(n(days[1].share)) % \(name(days[1]))." : ".") + (days.count > 3 ? " Mest vind \(name(most)) (\(n(most.share)) %), mindst \(name(least)) (\(n(least.share)) %)." : ""),
                    "Normalt ca. \(n(w.normal)) %. Meget vind giver som regel lave priser. Bruges i prognosen.")
            }
        }
        if let c = status.cables {
            row("cable.connector", "Kabler til udlandet", c.isEmpty ? "I orden" : "Begrænset", c.isEmpty ? "Ingen tydelige begrænsninger." : c.map(cable).joined(separator: " "),
                (c.isEmpty ? "" : "Så er der mindre plads til at sælge strøm, når det blæser, og til at købe, når det er stille. ") + "Gør ikke prognosen bedre, så det bruges ikke.")
        }
        if let g = status.gas {
            row("flame", "Gas og CO₂", "\(kr1(g)) €/MWh", "\(kr1(g)) €/MWh" + (status.co2.map { " og \(kr1($0)) €/ton." } ?? "."),
                [status.gas_day.flatMap(date).map { "Gas fra \(longDate($0))" }, status.co2_day.flatMap(date).map { "CO₂ fra \(longDate($0))" }].compactMap { $0 }.joined(separator: ", ") + ". " + used("Gas- og CO2-priser"))
        }
        if let a = status.nuclear_out_gw {
            row("atom", "Fransk atomkraft ude af drift", "\(kr1(a)) GW", "\(kr1(a)) GW.", (status.nuclear_day.flatMap(date).map { "Fra \(longDate($0)). " } ?? "") + used("Fransk atomkraft ude af drift"))
        }
        // Et ikon, denne udgave af iOS ikke kender, bliver til en avis
        ForEach(status.news ?? [], id: \.title) { n in row(UIImage(systemName: n.symbol) == nil ? "newspaper" : n.symbol, n.title, n.short ?? "", n.text, n.small) }
    }
    func row(_ symbol: String, _ title: String, _ short: String, _ text: String, _ small: String) -> some View {
        NewsRow(symbol: symbol, title: title, short: short, text: text, small: small)
    }
    func used(_ group: String) -> String { active.contains(group) ? "Bruges i prognosen." : "Hjælper kun lidt lige nu, så det tæller mindre med." }
    func name(_ d: Forecast.WindDay) -> String { date(d.day).map { dayNameLong($0, from: now) } ?? d.day }
    func n(_ v: Double) -> String { String(Int(v.rounded())) }
    func kr1(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "da_DK"))) }
    func cable(_ c: Forecast.Status.Cable) -> String {
        let pct = Int((c.mw / c.normal * 100).rounded())
        return "\(c.name) har \(pct < 2 ? "været ude af drift" : "højst kørt med \(pct) % af normal kapacitet")" + (c.since.flatMap(date).map { " siden \(longDate($0))" } ?? "") + "."
    }
}

/// En nyhed: overskriften og det vigtigste tal. Et tryk folder resten ud
struct NewsRow: View {
    let symbol: String, title: String, short: String, text: String, small: String
    @State var open = false
    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Image(systemName: symbol).foregroundStyle(.green).frame(width: 26)
                    Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Text(short).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(open ? 180 : 0))
                }
                if open {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(text)
                        Text(small).font(.footnote).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading).padding(.leading, 38)
                }
            }
            .padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nyhed").accessibilityHint(open ? "Folder sammen" : "Viser mere")
    }
}

/// En side med korte afsnit
struct Reading: View {
    let title: String, parts: [(String, String)]
    var body: some View {
        List(parts, id: \.0) { p in
            VStack(alignment: .leading, spacing: 5) { Text(p.0).font(.headline); Text((try? AttributedString(markdown: p.1)) ?? AttributedString(p.1)).foregroundStyle(.secondary) }.padding(.vertical, 4)
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

/// Hvem står bag, og hvorfor. Skrevet af Rasmus
let WHY = [
    "Jeg hedder Rasmus, og Ladetid er mit hobbyprojekt. Jeg savnede en reklamefri app, der viste elprisen både nu og de næste dage, så jeg nemmere kunne planlægge opladning af elbilen og bruge strømmen, når den er billigst.",
    "Jeg er civilingeniør og elsker at nørde data, sammenhænge og maskinlæring, så jeg byggede min egen prognose. Selvom det er et hobbyprojekt, viser de løbende test pæne resultater. Den har taget en del timer, og jeg synes kun, det er fedt, hvis andre også kan få glæde af den.",
]

let HOW = [
    ("Kendte priser først", "Priserne for i dag og i morgen er rigtige priser fra elbørsen, når de er offentliggjort omkring kl. 13. Resten af ugen er et bud."),
    ("Vejret bliver til strøm", "Vejrudsigten regnes om til strøm fra vind og sol i Danmark og nabolandene og til forventet forbrug. Resten skal dyrere kraftværker levere, og det styrer prisen."),
    ("51 vejrudsigter", "Vejret kan udvikle sig på mange måder. Derfor bruger Ladetid ikke kun én vejrudsigt, men også gennemsnittet af 51 udgaver af samme udsigt fra det europæiske vejrcenter ECMWF. Det gør især de sidste dage i ugen mere præcise. Mangler de, bruges den almindelige udsigt alene."),
    ("Tre modeller arbejder sammen", "To modeller har lært af timepriserne siden januar 2024. Den ene er god til sammenhænge, der ikke er lige linjer, og den anden er en kendt målestok i forskning i elpriser. Når det blæser meget, tæller en tredje model med, som kun ser på vejr og forbrug."),
    ("Den lærer af sine fejl", "Hver dag måler den, hvor meget den ramte ved siden af, og lægger en del af fejlen til de næste dage. En gang om ugen afprøver den, hvilke data der hjælper, og slår resten fra."),
    ("Usikkerheden", "Den er målt på, hvor meget prognosen har ramt ved siden af de seneste uger. Derfor bliver den større, når markedet er uroligt, og større jo længere frem du ser."),
    ("Ikke en chatbot", "Det er små, specialiserede modeller og ikke en sprogmodel. Appen er bygget med hjælp fra Claude."),
]
let LIMITS = [
    ("Forudse chok", "Pludselige pristoppe bliver næsten altid vist for lavt. Den 3. december 2026 kostede strømmen knap 10 kr, og modellen ville have forudsagt ca. 4 kr."),
    ("Ramme de negative priser", "Den finder kun omkring hver fjerde af de timer, hvor elbørsens pris er under nul."),
    ("Se alt", "Den regner ikke med kabler, der er ude af drift, eller stop på danske, tyske og svenske kraftværker. Noget af det kan du se under Hvad påvirker prisen lige nu? Den læser heller ikke nyheder."),
    ("Kende din regning", "Elselskabets tillæg er kun med, hvis du selv skriver det ind, og abonnementer er ikke med."),
    ("Det bedste råd", "Brug prognosen til at finde de billige timer, og tjek de rigtige priser om eftermiddagen, før du lader."),
]

/// Hvor tallene kommer fra. Licenserne kræver, at kilden nævnes, og at det står, når data er lavet om
struct Sources: View {
    let list: [(String, String, String)] = [
        ("Energinet", "Elpriser, gaspris, nettariffer, afgifter og strøm på kablerne (Energi Data Service)", "https://www.energidataservice.dk"),
        ("Open-Meteo", "Vejrudsigter. CC BY 4.0", "https://open-meteo.com"),
        ("ECMWF", "De 51 vejrudsigter, hentet hos Open-Meteo og dynamical.org. CC BY 4.0", "https://dynamical.org"),
        ("Energy-Charts.info", "Strøm fra vind, sol og kraftværker samt forbrug. CC BY 4.0", "https://www.energy-charts.info"),
        ("EDF", "Fransk atomkraft ude af drift. Licence Ouverte", "https://www.edf.fr"),
        ("MET Norway", "Vejrudsigt i reserve, omregnet af Ladetid. CC BY 4.0", "https://api.met.no"),
        ("ENTSO-E", "Meldinger om afbrudte kabler. CC BY 4.0", "https://transparency.entsoe.eu"),
        ("Instrat", "CO₂-pris. CC BY 4.0", "https://energy.instrat.pl"),
        ("Danish Electricity Price", "Netselskabernes egne, når opslaget er nede. © 2026 Kasper Dvinge, MIT", "https://github.com/Dvinge/danish-electricity-price"),
        ("Open EV Data", "En del af billistens batterier. © 2024 Tijs Teulings, MIT", "https://github.com/KilowattApp/open-ev-data"),
        ("Green Power Denmark", "Netselskab ud fra adresse (elnet.dk)", "https://elnet.dk"),
    ]
    var body: some View {
        List {
            Section {
                ForEach(list, id: \.0) { s in
                    Link(destination: URL(string: s.2)!) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) { Text(s.0).font(.headline); Text(s.1).font(.subheadline).foregroundStyle(.secondary) }
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)
                }
            } footer: {
                Text("Prognosen er beregnet ud fra disse data. Kilderne har ikke godkendt appen og er ikke ansvarlige for den.")
            }
        }
        .navigationTitle("Kilder og licenser").navigationBarTitleDisplayMode(.inline)
    }
}
