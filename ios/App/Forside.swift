// Forsiden er bygget som en vejrapp: prisen nu, de næste timer, de næste dage og derefter ladetid og graf. Tallene kommer fra Snapshot i Faelles/Priser.swift.
import Charts
import SwiftUI

/// Bilens ladeeffekt i kW. Bruges til at regne ud, hvad opladningen koster
let CHARGE_KW = 11.0

struct Front: View {
    @AppStorage("ladetimer") var hours = 4  // huskes på telefonen
    @Environment(\.scenePhase) var phase
    @State var forecast: Forecast?
    @State var failed = false
    @State var now = Date.now
    /// Den time, der står forrest i timestriben. Ændres både, når man ruller, og når man trykker på en dag
    @State var front: Date?
    @State var sheet: Sheet? = Demo.has("-widget") ? .widget : nil
    enum Sheet: String, Identifiable { case web, widget; var id: String { rawValue } }

    var body: some View {
        let s = forecast.flatMap { Snapshot($0, place: Place(hours: hours), at: now) }
        ZStack {
            Sky(price: s?.now ?? 0).ignoresSafeArea()
            if let s, let best = s.best {
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(spacing: 14) {
                            NowView(s: s)
                            HoursCard(s: s, best: best, front: $front).id("timer")
                            WeekCard(s: s) { day in
                                withAnimation {
                                    front = s.hours.first { $0.start >= day.start }?.id
                                    scroll.scrollTo("timer", anchor: .center)
                                }
                            }
                            .id("uge")
                            BestCard(s: s, best: best, hours: $hours).id("lad")
                            GraphCard(s: s).id("graf")
                            links
                        }
                        .padding(.horizontal, 16).padding(.bottom, 24)
                    }
                    .refreshable { await load() }
                    .onAppear { if let to = Demo.value("-rul") { scroll.scrollTo(to, anchor: .bottom) } }
                }
            } else if forecast != nil || failed {
                ContentUnavailableView {
                    Label("Ingen aktuelle priser", systemImage: "wifi.slash")
                } description: {
                    Text("Prognosen kunne ikke hentes, eller den er for gammel.")
                } actions: {
                    Button("Prøv igen") { Task { await load() } }.buttonStyle(.bordered)
                }
            } else {
                ProgressView()
            }
        }
        // Dækker bag uret, så indholdet ikke løber ind over det, når man ruller
        .overlay(alignment: .top) {
            Color.clear.frame(height: 0).background(Level(s?.now ?? 0).sky[0], ignoresSafeAreaEdges: .top)
        }
        .foregroundStyle(.white)
        .tint(.white)
        .monospacedDigit()
        .preferredColorScheme(.dark)
        .task { await load() }
        // Hent nyt, når man vender tilbage til appen
        .onChange(of: phase) { _, p in if p == .active { Task { await load() } } }
        .sheet(item: $sheet) { which in
            switch which {
            case .web: Web(url: WEB).ignoresSafeArea(edges: .bottom)
            case .widget: Gallery()
            }
        }
    }

    var links: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { sheet = .web } label: { Label("Om prognosen", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity) }
                Button { sheet = .widget } label: { Label("Widget", systemImage: "square.grid.2x2").frame(maxWidth: .infinity) }
            }
            .font(.subheadline.weight(.semibold)).buttonStyle(.bordered).controlSize(.large)
            Text("Prisen er med moms, nettarif og afgifter. Prognosen er et bud og kan ramme forkert.")
                .font(.footnote).opacity(0.7).multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    func load() async {
        // Vis de seneste priser fra telefonen med det samme, mens de nye bliver hentet
        if forecast == nil { forecast = Store.saved }
        let f = await Store.load()
        now = .now
        if let f { forecast = f }
        failed = f == nil
    }
}

/// Øverst, som i en vejrapp: sted, prisen nu og dagens højeste og laveste
struct NowView: View {
    let s: Snapshot
    var body: some View {
        VStack(spacing: 0) {
            Text(s.place.name).font(.title2.weight(.medium))
            Text(kr(s.now)).font(.system(size: 76, weight: .thin))
            Label("kr/kWh lige nu", systemImage: Level(s.now).symbol).labelStyle(Tight()).font(.headline.weight(.medium))
            Text("H: \(kr(s.high))  L: \(kr(s.low))").font(.headline.weight(.medium)).opacity(0.85).padding(.top, 2)
        }
        .padding(.top, 12).padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }
}

/// En gennemsigtig boks med en lille overskrift
struct Card<Content: View>: View {
    let title: String, symbol: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).labelStyle(Tight()).font(.footnote.weight(.semibold)).opacity(0.7)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 20))
    }
}

/// Ugens timer på en stribe, man kan rulle i. Overskriften følger med og viser, hvilken dag man er nået til
struct HoursCard: View {
    let s: Snapshot, best: Window
    @Binding var front: Date?

    var body: some View {
        let first = s.hours.first { $0.id == front } ?? s.hours[0]
        Card(title: dayTitle(first.start), symbol: "clock") {
            Text(summary).font(.subheadline)
            Divider().overlay(.white.opacity(0.2))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(s.hours) { h in column(h) }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $front, anchor: .leading)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))  // et hurtigt stryg må gerne nå flere døgn frem
            .accessibilityIdentifier("timer")
            .padding(.horizontal, -8)
        }
    }

    /// Én time: tid, symbol og pris. Døgnets første time viser dagen og får en streg foran. Ladetiden har lys baggrund
    func column(_ h: Hour) -> some View {
        let l = Level(h.price), now = h.id == s.hours[0].id, midnight = h.hour == 0 && !now
        let charge = best.start <= h.start && h.start < best.end
        return VStack(spacing: 8) {
            Text(now ? "Nu" : midnight ? dayName(h.start, from: s.date, short: true).capFirst : two(h.hour))
                .font(.subheadline.weight(now || midnight ? .bold : .medium))
            Image(systemName: charge ? "powerplug.fill" : l.symbol).font(.title3).foregroundStyle(charge ? .white : l.color).frame(height: 24)
            Text(kr(h.price)).font(.body.weight(.semibold)).opacity(h.known || charge ? 1 : 0.8)
        }
        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        .frame(width: 56).padding(.vertical, 8)
        // Ét samlet lyst felt med runde hjørner i begge ender
        .background {
            if charge {
                let start = h.start == best.start, end = h.start.addingTimeInterval(3600) == best.end
                UnevenRoundedRectangle(topLeadingRadius: start ? 12 : 0, bottomLeadingRadius: start ? 12 : 0, bottomTrailingRadius: end ? 12 : 0, topTrailingRadius: end ? 12 : 0)
                    .fill(Color(red: 0.25, green: 0.45, blue: 0.37)).padding(.trailing, end ? 0 : -1)
            }
        }
        .overlay(alignment: .leading) { if midnight { Rectangle().fill(.white.opacity(0.3)).frame(width: 1) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dayNameLong(h.start, from: s.date)) klokken \(h.hour): \(kr(h.price)) kroner" + (h.known ? "" : ", prognose") + (charge ? ", bedste ladetid" : ""))
    }

    /// "I dag", "I morgen" eller "Mandag 28. december"
    func dayTitle(_ d: Date) -> String {
        let name = dayNameLong(d, from: s.date).capFirst
        if name.hasPrefix("I ") { return name }
        return name + " " + d.formatted(Date.FormatStyle(locale: Locale(identifier: "da_DK"), timeZone: dk.timeZone).day().month(.wide))
    }
    var summary: String {
        let lad = "Lad \(dayNameLong(best.start, from: s.date)) kl. \(best.span)."
        guard let f = s.hours.first(where: { !$0.known }) else { return lad }
        let last = f.start.addingTimeInterval(-3600)
        return lad + (f.id == s.hours[0].id ? " Alle priser er prognose." : " Priserne er kendte til og med \(dayNameLong(last, from: s.date)), resten er prognose.")
    }
}

/// Hvornår skal bilen lade, og hvad koster det?
struct BestCard: View {
    let s: Snapshot, best: Window
    @Binding var hours: Int

    var body: some View {
        let kwh = Double(s.place.hours) * CHARGE_KW
        Card(title: best.known ? "Bedste tidspunkt at lade" : "Bedste tidspunkt at lade, ifølge prognosen", symbol: "powerplug.fill") {
            Text("\(dayNameLong(best.start, from: s.date).capFirst) kl. \(best.span)").font(.title.bold()).minimumScaleFactor(0.7).lineLimit(1)
            HStack(alignment: .top, spacing: 24) {
                number(best.known ? kr(best.price) : "\(kr(best.lo))–\(kr(best.hi))", best.known ? "kr/kWh" : "kr/kWh, bedste bud \(kr(best.price))")
                number(best.known ? "\(whole(best.price * kwh)) kr" : "\(whole(best.lo * kwh))–\(whole(best.hi * kwh)) kr", "for opladningen")
            }
            if let note { Text(note).font(.subheadline).opacity(0.9) }
            Divider().overlay(.white.opacity(0.2))
            Stepper(value: $hours, in: 1...12) {
                Text("\(hours) ladetimer").font(.body.weight(.medium))
                Text("Ca. \(whole(kwh)) kWh ved \(whole(CHARGE_KW)) kW").font(.footnote).opacity(0.7)
            }
        }
        .sensoryFeedback(.selection, trigger: hours)
    }

    /// Samme råd som på websiden
    var note: String? {
        if best.start <= s.date { return "Du kan lige så godt starte med det samme." }
        if !best.known, let k = s.bestKnown {
            return "Vil du være sikker på prisen, så lad \(dayNameLong(k.start, from: s.date)) kl. \(k.span) til \(kr(k.price)) kr/kWh."
        }
        return nil
    }
    func number(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(big).font(.title3.weight(.semibold))
            Text(small).font(.footnote).opacity(0.7)
        }
    }
    func whole(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "da_DK"))) }
}

/// Grafen. Træk fingeren hen over den for at se en time
struct GraphCard: View {
    let s: Snapshot
    @State var week = !Demo.has("-doegn")
    @State var touched: Date?  // hvor fingeren er lige nu
    /// Den valgte time. Bliver stående, når fingeren slippes
    @State var picked: Date? = Demo.value("-time").flatMap(Double.init).map { Date.now.addingTimeInterval($0 * 3600) }

    var body: some View {
        let shown = week ? s.hours : Array(s.hours.prefix(48))
        let hour = picked.flatMap { t in shown.last { $0.start <= t } }
        let from = shown.first!.start, to = shown.last!.start.addingTimeInterval(3600)
        let top = max(1, shown.map(\.hi).max()! * 1.12), bottom = min(0, shown.map(\.lo).min()!)
        Card(title: "Pris time for time", symbol: "chart.xyaxis.line") {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    if let h = hour {
                        Text("\(kr(h.price)) kr").font(.title3.weight(.semibold))
                        Text("\(dayName(h.start, from: s.date).capFirst) kl. \(two(h.hour))" + (h.known ? ", kendt pris" : " (\(kr(h.lo))–\(kr(h.hi)))")).font(.footnote).opacity(0.75)
                    } else {
                        Text("Træk hen over grafen").font(.title3.weight(.semibold))
                        Text("for at se prisen og usikkerheden").font(.footnote).opacity(0.75)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.8)  // altid to linjer, så grafen ikke hopper, når man vælger en time
                Spacer()
                Picker("Periode", selection: $week) { Text("48 t").tag(false); Text("Uge").tag(true) }
                    .pickerStyle(.segmented).frame(width: 116)
            }
            Chart {
                // Det bedste tidspunkt at lade
                if let b = s.best, b.start < to {
                    RectangleMark(xStart: .value("Fra", b.start), xEnd: .value("Til", min(b.end, to))).foregroundStyle(.white.opacity(0.22))
                }
                // Usikkerheden
                ForEach(shown) { h in
                    AreaMark(x: .value("Tid", h.start), yStart: .value("Lav", h.lo), yEnd: .value("Høj", h.hi)).foregroundStyle(.white.opacity(0.16))
                }
                ForEach(shown) { h in
                    LineMark(x: .value("Tid", h.start), y: .value("Pris", h.price)).foregroundStyle(.white)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                }
                // Her holder de kendte priser op
                if let f = shown.first(where: { !$0.known }), f.start > from {
                    RuleMark(x: .value("Prognose", f.start)).foregroundStyle(.white.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .trailing, alignment: .top, spacing: 4) { Text("Prognose").font(.caption2).opacity(0.7) }
                }
                if let h = hour {
                    RuleMark(x: .value("Valgt", h.start)).foregroundStyle(.white.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Valgt", h.start), y: .value("Pris", h.price)).foregroundStyle(.white).symbolSize(70)
                }
            }
            .chartXScale(domain: from...to)
            .chartYScale(domain: bottom...top)
            .chartXSelection(value: $touched)
            .onChange(of: touched) { _, t in if let t { picked = t } }
            .chartXAxis {
                AxisMarks(values: ticks(from, to)) { v in
                    AxisGridLine().foregroundStyle(.white.opacity(0.12))
                    AxisValueLabel(anchor: .topLeading) {
                        if let d = v.as(Date.self) {
                            Text(week ? dayName(d, from: s.date, short: true).capFirst.replacingOccurrences(of: ".", with: "") : two(dk.component(.hour, from: d))).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine().foregroundStyle(.white.opacity(0.12))
                    AxisValueLabel { if let p = v.as(Double.self) { Text(kr(p)).foregroundStyle(.white.opacity(0.7)) } }
                }
            }
            .frame(height: 200)
            .accessibilityLabel("Graf over elprisen time for time").accessibilityIdentifier("graf")
            HStack(spacing: 14) {
                key(0.35, "Bedste ladetid")
                key(0.16, "Usikkerhed")
            }
            .font(.caption).accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: hour?.id)
    }

    /// Streger på x-aksen: midnat i ugevisningen, ellers hver sjette time
    func ticks(_ from: Date, _ to: Date) -> [Date] {
        var t = dk.startOfDay(for: from), out: [Date] = []
        while t < to {
            // Udelad en streg helt ude i kanten, hvor der ikke er plads til teksten
            if t >= from, to.timeIntervalSince(t) > (week ? 12 : 3) * 3600 { out.append(t) }
            t = dk.date(byAdding: week ? .day : .hour, value: week ? 1 : 6, to: t)!
        }
        return out
    }
    func key(_ opacity: Double, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(.white.opacity(opacity)).frame(width: 14, height: 10)
            Text(text).opacity(0.75)
        }
    }
}

/// Ugens dage med dagens billigste og dyreste time, som i en vejrapp. Et tryk på en dag viser dens timer i striben ovenover
struct WeekCard: View {
    let s: Snapshot
    let open: (Day) -> Void
    var body: some View {
        let low = s.days.map(\.low).min()!, high = max(s.days.map(\.high).max()!, low + 0.01)
        Card(title: "De næste dage", symbol: "calendar") {
            VStack(spacing: 0) {
                ForEach(s.days) { d in
                    let best = s.best.map { dk.isDate($0.start, inSameDayAs: d.start) } ?? false
                    if d.id != s.days[0].id { Divider().overlay(.white.opacity(0.15)) }
                    Button { open(d) } label: { HStack(spacing: 10) {
                        Text(dayName(d.start, from: s.date, short: true).capFirst).font(.body.weight(.semibold)).frame(width: 52, alignment: .leading)
                        Image(systemName: best ? "powerplug.fill" : Level(d.price).symbol).foregroundStyle(best ? .white : Level(d.price).color).frame(width: 24)
                        Text(kr(d.low)).opacity(0.75).frame(width: 46, alignment: .trailing)
                        GeometryReader { g in
                            let a = (d.low - low) / (high - low) * g.size.width, b = (d.high - low) / (high - low) * g.size.width
                            Capsule().fill(.white.opacity(0.14))
                            Capsule().fill(LinearGradient(colors: [Level(d.low).color, Level(d.high).color], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, b - a)).offset(x: min(a, g.size.width - 6))
                        }
                        .frame(height: 5)
                        Text(kr(d.high)).frame(width: 46, alignment: .trailing)
                    }
                    .padding(.vertical, 11).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dag-\(s.days.firstIndex { $0.id == d.id } ?? 0)")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(dayNameLong(d.start, from: s.date)): fra \(kr(d.low)) til \(kr(d.high)) kroner" + (best ? ", bedste dag at lade" : ""))
                }
            }
        }
    }
}

/// Startvalg til skærmbilleder i simulatoren, fx "-rul graf" eller "-time 30"
enum Demo {
    static func has(_ a: String) -> Bool { ProcessInfo.processInfo.arguments.contains(a) }
    static func value(_ a: String) -> String? {
        let v = ProcessInfo.processInfo.arguments
        return v.firstIndex(of: a).flatMap { $0 + 1 < v.count ? v[$0 + 1] : nil }
    }
}
