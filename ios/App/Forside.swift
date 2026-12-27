// Forsiden er bygget som en vejrapp: prisen nu, de næste timer, de næste dage og derefter ladetid og graf. Tallene kommer fra Snapshot i Faelles/Priser.swift.
import Charts
import SwiftUI

/// Hele appen: ét sted pr. side, som man stryger imellem, og en bjælke forneden
struct Front: View {
    @Environment(\.scenePhase) var phase
    @StateObject var places = Places()
    @State var forecast: Forecast?
    @State var failed = false
    @State var now = Date.now
    @State var sheet: Sheet? = Demo.has("-widget") ? .widget : Demo.has("-steder") ? .places : Demo.has("-om") ? .about : nil
    enum Sheet: String, Identifiable { case about, widget, places; var id: String { rawValue } }

    var body: some View {
        let price = forecast.flatMap { Snapshot($0, place: places.shown, at: now)?.now } ?? 0
        Group {
            if !places.welcomed {
                Welcome(places: places, forecast: forecast)
            } else {
                ZStack {
                    Sky(price: price).ignoresSafeArea()
                    pages
                }
                // Dækker bag uret, så indholdet ikke løber ind over det, når man ruller
                .overlay(alignment: .top) {
                    Color.clear.frame(height: 0).background(Level(price).sky[0], ignoresSafeAreaEdges: .top)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { bar(Level(price).sky[1]) }
                .foregroundStyle(.white)
                .tint(.white)
                .monospacedDigit()
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
        // Skift til den nye time, selv om appen bare står åben
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { t in
            if !dk.isDate(t, equalTo: now, toGranularity: .hour) { now = t }
        }
        // Hent nyt, når man vender tilbage til appen
        .onChange(of: phase) { _, p in if p == .active { Task { await load() } } }
        .sheet(item: $sheet) { which in
            switch which {
            case .about: if let f = forecast { About(forecast: f, place: places.shown, now: now) } else { ProgressView() }
            case .widget: Gallery(places: places.list)
            case .places: PlacesList(places: places, forecast: forecast, now: now)
            }
        }
    }

    @ViewBuilder var pages: some View {
        if let f = forecast, Snapshot(f, place: places.shown, at: now).map({ $0.hours.count > 12 }) == true {
            TabView(selection: $places.current) {
                ForEach($places.list) { $p in
                    PlacePage(forecast: f, places: places, place: $p, now: now, sheet: $sheet, load: load).tag(p.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        } else if forecast != nil || failed {
            ContentUnavailableView {
                Label("Ingen aktuelle priser", systemImage: "wifi.slash")
            } description: {
                Text("Prognosen kunne ikke hentes, eller den er for gammel.")
            } actions: {
                Button("Prøv igen") { Task { await load() } }.buttonStyle(.bordered)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Prikker for stederne og knappen til listen, som i en vejrapp
    func bar(_ color: Color) -> some View {
        ZStack {
            if places.list.count > 1 {
                HStack(spacing: 8) {
                    ForEach(places.list) { p in Circle().fill(.white.opacity(p.id == places.current ? 1 : 0.35)).frame(width: 7, height: 7) }
                }
                .accessibilityHidden(true)
            }
            HStack {
                Spacer()
                Button { sheet = .places } label: { Image(systemName: "list.bullet").font(.title3).frame(width: 44, height: 44) }
                    .accessibilityLabel("Steder")
            }
        }
        .padding(.horizontal, 16)
        .background(color, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.15)).frame(height: 0.5) }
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

/// Siden for ét sted
struct PlacePage: View {
    let forecast: Forecast
    @ObservedObject var places: Places
    @Binding var place: Place
    let now: Date
    @Binding var sheet: Front.Sheet?
    let load: () async -> Void
    /// Den time, der står forrest i timestriben. Ændres både, når man ruller, og når man trykker på en dag
    @State var front: Date?
    @State var deadline: Date?

    var body: some View {
        if let s = Snapshot(forecast, place: place, at: now, deadline: deadline.flatMap { $0 > now ? $0 : nil }) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 14) {
                        VStack(spacing: 0) {
                            title
                            NowView(s: s)
                        }
                        HoursCard(s: s, best: s.best, front: $front).id("timer")
                        WeekCard(s: s) { day in
                            withAnimation {
                                front = s.hours.first { $0.start >= day.start }?.id
                                scroll.scrollTo("timer", anchor: .center)
                            }
                        }
                        BestCard(s: s, hours: $place.hours, deadline: $deadline)
                        GraphCard(s: s)
                        links(s)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
                .refreshable { await load() }
            }
        }
    }

    /// Stedets navn. Er der flere steder, åbner et tryk en menu, så man ikke behøver at kende strygebevægelsen
    @ViewBuilder var title: some View {
        let name = Text(place.name).font(.title2.weight(.medium))
        if places.list.count > 1 {
            Menu {
                Picker("Sted", selection: $places.current) {
                    ForEach(places.list) { Text($0.name).tag($0.id) }
                }
                Button { sheet = .places } label: { Label("Rediger steder", systemImage: "list.bullet") }
            } label: {
                HStack(spacing: 6) { name; Image(systemName: "chevron.down").font(.footnote.weight(.bold)).opacity(0.75) }
                    .padding(.horizontal, 20).padding(.top, 12).contentShape(Rectangle())
            }
            .accessibilityLabel("\(place.name), skift sted")
        } else {
            name.padding(.top, 12)
        }
    }

    func links(_ s: Snapshot) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { sheet = .about } label: { Label("Om prognosen", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity) }
                Button { sheet = .widget } label: { Label("Widget", systemImage: "square.grid.2x2").frame(maxWidth: .infinity) }
            }
            .font(.subheadline.weight(.semibold)).buttonStyle(.bordered).controlSize(.large)
            Text("Prisen er med moms, nettarif fra \(forecast.grids[place.grid]?.name ?? "netselskabet") og afgifter\(place.supplement == 0 ? ", men uden elselskabets tillæg" : " og elselskabets tillæg"). Prognosen er et bud og kan ramme forkert.")
            if let t = updated { Text("Prognosen er fra \(dayName(t, from: now)) kl. \(two(dk.component(.hour, from: t))).\(two(dk.component(.minute, from: t))).") }
        }
        .font(.footnote).opacity(0.8).multilineTextAlignment(.center)
        .padding(.top, 4)
    }
    /// Tidspunktet i data.json er UTC med mikrosekunder. Sekunderne er nok
    var updated: Date? { ISO8601DateFormatter().date(from: forecast.updated.prefix(19) + "Z") }
}

/// Øverst, som i en vejrapp: prisen nu og dagens højeste og laveste
struct NowView: View {
    let s: Snapshot
    var body: some View {
        VStack(spacing: 0) {
            Text(kr(s.now)).font(.system(size: 76, weight: .thin))
            Label("kr/kWh lige nu", systemImage: Level(s.now).symbol).labelStyle(Tight()).font(.headline.weight(.medium))
            Text("H: \(kr(s.high))  L: \(kr(s.low))").font(.headline.weight(.medium)).opacity(0.85).padding(.top, 2)
        }
        .padding(.bottom, 10)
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
    let s: Snapshot, best: Window?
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
        let charge = best.map { $0.start <= h.start && h.start < $0.end } ?? false
        return VStack(spacing: 8) {
            Text(now ? "Nu" : midnight ? dayName(h.start, from: s.date, short: true).capFirst : two(h.hour))
                .font(.subheadline.weight(now || midnight ? .bold : .medium))
            Image(systemName: charge ? s.place.bestSymbol : l.symbol).font(.title3).foregroundStyle(charge ? .white : l.color).frame(height: 24)
            Text(kr(h.price)).font(.body.weight(.semibold)).opacity(h.known || charge ? 1 : 0.8)
        }
        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        .frame(width: 56).padding(.vertical, 8)
        // Ét samlet lyst felt med runde hjørner i begge ender
        .background {
            if charge {
                let start = h.start == best?.start, end = h.start.addingTimeInterval(3600) == best?.end
                UnevenRoundedRectangle(topLeadingRadius: start ? 12 : 0, bottomLeadingRadius: start ? 12 : 0, bottomTrailingRadius: end ? 12 : 0, topTrailingRadius: end ? 12 : 0)
                    .fill(Color(red: 0.25, green: 0.45, blue: 0.37)).padding(.trailing, end ? 0 : -1)
            }
        }
        .overlay(alignment: .leading) { if midnight { Rectangle().fill(.white.opacity(0.3)).frame(width: 1) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dayNameLong(h.start, from: s.date)) klokken \(h.hour): \(kr(h.price)) kroner" + (h.known ? "" : ", prognose") + (charge ? ", bedste tidspunkt" : ""))
    }

    /// "I dag", "I morgen" eller "Mandag 28. december"
    func dayTitle(_ d: Date) -> String {
        let name = dayNameLong(d, from: s.date).capFirst
        if name.hasPrefix("I ") { return name }
        return name + " " + d.formatted(Date.FormatStyle(locale: Locale(identifier: "da_DK"), timeZone: dk.timeZone).day().month(.wide))
    }
    var summary: String {
        let lad = best.map { "\(s.place.hasCar ? "Lad" : "Billigst") \(dayNameLong($0.start, from: s.date)) kl. \($0.span)." } ?? ""
        guard let f = s.hours.first(where: { !$0.known }) else { return lad }
        let last = f.start.addingTimeInterval(-3600)
        return lad + (f.id == s.hours[0].id ? " Alle priser er prognose." : " Priserne er kendte til og med \(dayNameLong(last, from: s.date)), resten er prognose.")
    }
}

extension Place {
    /// Symbolet for det bedste tidspunkt: et stik, eller en stjerne, når man ikke har elbil
    var bestSymbol: String { hasCar ? "powerplug.fill" : "star.fill" }
}

/// Hvornår er det billigst, og hvad koster en opladning?
struct BestCard: View {
    let s: Snapshot
    @Binding var hours: Int
    @Binding var deadline: Date?

    var body: some View {
        let car = s.place.hasCar, kwh = Double(s.place.hours) * s.place.kw
        let title = car ? "Bedste tidspunkt at lade" : "Billigste tidspunkt"
        Card(title: s.best?.known == false ? title + ", ifølge prognosen" : title, symbol: s.place.bestSymbol) {
            if let best = s.best {
                Text("\(dayNameLong(best.start, from: s.date).capFirst) kl. \(best.span)").font(.title.bold()).minimumScaleFactor(0.7).lineLimit(1)
                HStack(alignment: .top, spacing: 24) {
                    number(best.known ? kr(best.price) : "\(kr(best.lo))–\(kr(best.hi))", best.known ? "kr/kWh" : "kr/kWh, bedste bud \(kr(best.price))")
                    if car { number(best.known ? "\(whole(best.price * kwh)) kr" : "\(whole(best.lo * kwh))–\(whole(best.hi * kwh)) kr", "for opladningen") }
                }
                if let note = note(best) { Text(note).font(.subheadline).opacity(0.9) }
            } else {
                Text("Kan ikke nås").font(.title.bold())
                Text("Vælg en senere frist eller færre timer.").font(.subheadline).opacity(0.9)
            }
            Divider().overlay(.white.opacity(0.2))
            Stepper(value: $hours, in: 1...12) {
                Text(car ? (hours == 1 ? "1 ladetime" : "\(hours) ladetimer") : (hours == 1 ? "1 time" : "\(hours) timer i træk")).font(.body.weight(.medium))
                if car { Text("Ca. \(whole(kwh)) kWh ved \(s.place.kw.formatted(.number.locale(Locale(identifier: "da_DK")))) kW").font(.footnote).opacity(0.7) }
            }
            Divider().overlay(.white.opacity(0.2))
            HStack {
                Text("Færdig senest").font(.body.weight(.medium))
                Spacer()
                // Hver morgen kl. 07 i ugen, som på websiden
                Menu {
                    Button("Når som helst i ugen") { deadline = nil }
                    ForEach(s.hours.dropFirst().filter { $0.hour == 7 }) { h in
                        Button("\(dayNameLong(h.start, from: s.date).capFirst) kl. 07") { deadline = h.start }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(deadline.map { "\(dayNameLong($0, from: s.date).capFirst) kl. 07" } ?? "Når som helst")
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }
                    .font(.body.weight(.semibold)).frame(minHeight: 36)
                }
                .accessibilityIdentifier("frist")
            }
        }
        .sensoryFeedback(.selection, trigger: hours)
    }

    /// Samme råd som på websiden
    func note(_ best: Window) -> String? {
        if best.start <= s.date { return s.place.hasCar ? "Du kan lige så godt starte med det samme." : "Det er billigst lige nu." }
        if !best.known, let k = s.bestKnown {
            return "Vil du være sikker på prisen, så \(s.place.hasCar ? "lad" : "vælg") \(dayNameLong(k.start, from: s.date)) kl. \(k.span) til \(kr(k.price)) kr/kWh."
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
                key(0.35, s.place.hasCar ? "Bedste ladetid" : "Billigste tidspunkt")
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
                        Image(systemName: best ? s.place.bestSymbol : Level(d.price).symbol).foregroundStyle(best ? .white : Level(d.price).color).frame(width: 24)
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
                    .accessibilityLabel("\(dayNameLong(d.start, from: s.date)): fra \(kr(d.low)) til \(kr(d.high)) kroner" + (best ? ", bedste dag" : ""))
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
