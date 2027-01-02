// Forsiden er bygget som en vejrapp: prisen nu, de næste timer, de næste dage og derefter ladetid og graf. Tallene kommer fra Snapshot i Faelles/Priser.swift.
import SwiftUI

/// Hele appen: ét sted pr. side, som man stryger imellem, og en bjælke forneden
struct Front: View {
    @Environment(\.scenePhase) var phase
    @StateObject var places = Places()
    @State var forecast: Forecast?
    @State var failed = false
    @State var now = Demo.now
    @State var sheet: Sheet? = Demo.has("-widget") ? .widget : Demo.has("-steder") ? .places : Demo.has("-om") ? .about : nil
    enum Sheet: String, Identifiable { case about, widget, places, alerts; var id: String { rawValue } }

    var body: some View {
        let price = Demo.has("-dyr") ? 2.5 : forecast.flatMap { Snapshot($0, place: places.shown, at: now)?.now } ?? 0  // -dyr: farven til et skærmbillede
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
            if !Demo.has("-kl"), !dk.isDate(t, equalTo: now, toGranularity: .hour) { now = t }
        }
        // Hent nyt, når man vender tilbage til appen
        .onChange(of: phase) { _, p in if p == .active { Task { await load() } } }
        // Andre steder, ladetimer eller netselskaber giver andre varsler
        .onChange(of: places.list) { _, l in if let forecast { Alerts.update(forecast, l) } }
        .sheet(item: $sheet) { which in
            switch which {
            case .about: if let f = forecast { About(forecast: f, place: places.shown, now: now) } else { ProgressView() }
            case .widget: Gallery(places: places.list)
            case .places: PlacesList(places: places, forecast: forecast, now: now)
            case .alerts: AlertsPage(places: places.list, forecast: forecast)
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
                Button { sheet = .alerts } label: { Image(systemName: Alerts.on ? "bell.fill" : "bell").font(.title3).frame(width: 44, height: 44) }
                    .accessibilityLabel("Varsler").accessibilityIdentifier("varsler")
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
        now = Demo.now
        if let f { forecast = Demo.has("-fare") ? f.expensive : f }
        failed = f == nil
        if let forecast, places.welcomed { Alerts.update(forecast, places.list) }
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
    /// Den periode, der er valgt i tabellen og bliver vist i grafen
    @State var focus: Focus?
    /// .regular på en iPad. Smalle vinduer på iPad ser ud som på telefonen
    @Environment(\.horizontalSizeClass) var width

    var body: some View {
        if let s = Snapshot(forecast, place: place, at: now) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 14) {
                        VStack(spacing: 0) {
                            title
                            NowView(s: s)
                        }
                        // Det vigtigste i Ladetid står først, lige under prisen nu
                        if width == .regular {
                            // iPad: rådet og ugens dage ved siden af hinanden, og grafen i hele bredden
                            HStack(alignment: .top, spacing: 14) {
                                BestCard(s: s, place: $place)
                                daily(s, scroll)
                            }
                            graph(s)
                            links(s).frame(maxWidth: 520)
                        } else {
                            BestCard(s: s, place: $place)
                            graph(s)
                            daily(s, scroll)
                            links(s)
                        }
                    }
                    .padding(.horizontal, width == .regular ? 28 : 16).padding(.bottom, 24)
                    .frame(maxWidth: 1100).frame(maxWidth: .infinity)
                }
                .refreshable { await load() }
            }
        }
    }

    func graph(_ s: Snapshot) -> some View { GraphCard(s: s, focus: $focus).id("grafkort") }
    func daily(_ s: Snapshot, _ scroll: ScrollViewProxy) -> some View {
        DailyCard(s: s) { show(Focus(start: $0.start, end: $0.end), scroll) }
    }

    /// Ruller til grafen og viser den valgte periode
    func show(_ f: Focus, _ scroll: ScrollViewProxy) {
        withAnimation {
            focus = f
            scroll.scrollTo("grafkort", anchor: .top)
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
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button { sheet = .about } label: { Label("Om prognosen", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity) }
                    Button { sheet = .widget } label: { Label("Widget", systemImage: "square.grid.2x2").frame(maxWidth: .infinity) }
                }
                Recommend()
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
                // Enheden starter lige efter tallet, uanset tekststørrelse, og tallet bliver stående midt på
                .overlay(alignment: .bottomTrailing) {
                    Text("kr/kWh").font(.subheadline.weight(.medium)).opacity(0.8).fixedSize().padding(.leading, 6).padding(.bottom, 16)
                        .alignmentGuide(.trailing) { $0[.leading] }
                }
            Label("\(Level(s.now).word) lige nu", systemImage: Level(s.now).symbol).labelStyle(Tight()).font(.headline.weight(.medium))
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

/// En periode, der er valgt i tabellen "Bedste periode hver dag". Et nyt id hver gang, så et ekstra tryk på samme dag også ruller derhen
struct Focus: Equatable {
    let id = UUID()
    let start: Date, end: Date
}

extension Place {
    /// Symbolet for det bedste tidspunkt: et stik, eller en stjerne, når man ikke har elbil
    var bestSymbol: String { hasCar ? "powerplug.fill" : "star.fill" }
}

/// Hvornår er det billigst, og hvad koster en opladning?
struct BestCard: View {
    let s: Snapshot
    @Binding var place: Place
    var hours: Int { place.hours }
    @State var picking = false  // er arket med fristen åbent?
    @AppStorage("fristtime") var clock = 7  // klokkeslættet i "Færdig senest"

    /// Er forklaringen af usikkerheden foldet ud?
    @State var open = false

    var body: some View {
        let car = s.place.hasCar, kwh = s.place.kwh
        Card(title: car ? "Bedste tidspunkt at lade" : "Billigste tidspunkt", symbol: s.place.bestSymbol) {
            if let best = s.best {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(dayNameLong(best.start, from: s.date).capFirst) \(longDate(best.start))").font(.headline)
                    Text("kl. \(best.span)").font(.largeTitle.bold())
                }
                .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
                HStack(alignment: .center, spacing: 8) {
                    // Ét bud. Hvor meget det kan svinge, ligger bag knappen
                    VStack(alignment: .leading, spacing: 0) {
                        let ca = best.known ? "" : "ca. "
                        Text(car ? "\(ca)\(whole(best.price * kwh)) kr" : "\(ca)\(kr(best.price)) kr/kWh").font(.title2.weight(.semibold))
                        if car { Text("\(kr(best.price)) kr/kWh").font(.subheadline).opacity(0.75) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if best.known {
                        Text("Kendt pris").font(.subheadline.weight(.medium)).opacity(0.75)
                    } else {
                        Button { withAnimation(.snappy) { open.toggle() } } label: {
                            HStack(spacing: 5) {
                                Text("Prognose")
                                Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(open ? 180 : 0))
                            }
                            .font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .overlay { Capsule().stroke(.white.opacity(0.5), lineWidth: 1) }.contentShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("usikkerhed")
                        .accessibilityLabel("Prognose").accessibilityHint(open ? "Skjuler usikkerheden" : "Viser, hvor meget prisen kan svinge")
                    }
                }
                if Demo.has("-sikker"), !open, !best.known, let k = s.bestKnown, best.start > s.date {
                    Text("Sikker pris: \(dayNameLong(k.start, from: s.date)) kl. \(k.span), \(car ? "\(whole(k.price * kwh)) kr" : "\(kr(k.price)) kr/kWh")").font(.subheadline).opacity(0.9)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                if open, !best.known {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(car ? "\(whole(best.lo * kwh))–\(whole(best.hi * kwh)) kr" : "\(kr(best.lo))–\(kr(best.hi)) kr/kWh").font(.headline)
                        Text((car ? "\(kr(best.lo))–\(kr(best.hi)) kr/kWh. " : "") + "Så meget kan prisen svinge. Den rigtige pris ligger inden for cirka 8 ud af 10 gange.")
                        if let k = s.bestKnown, best.start > s.date {
                            Text("Vil du være sikker på prisen, så \(car ? "lad" : "vælg") \(dayNameLong(k.start, from: s.date)) kl. \(k.span) til \(kr(k.price)) kr/kWh.")
                        }
                    }
                    .font(.subheadline).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                }
                if best.start <= s.date { Text(car ? "Du kan lige så godt starte med det samme." : "Det er billigst lige nu.").font(.subheadline).opacity(0.9) }
                if let m = s.maybe {
                    Text("Det bliver måske lidt billigere \(dayNameLong(m.start, from: s.date)) kl. \(m.span), men det er en prognose.").font(.subheadline).opacity(0.9)
                        .accessibilityIdentifier("maaske")
                }
            } else {
                Text("Kan ikke nås").font(.title.bold())
                Text("Vælg en senere frist eller færre timer.").font(.subheadline).opacity(0.9)
            }
            Divider().overlay(.white.opacity(0.2))
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(car ? "Ladetimer" : "Timer i træk").font(.body.weight(.medium))
                    if car { Text("Ca. \(whole(kwh)) kWh" + (s.place.duration.map { ", \($0)" } ?? "")).font(.footnote).opacity(0.7) }
                }
                Spacer(minLength: 0)
                round("minus", "Færre timer", hours > 1) { place.charge(hours: hours - 1) }
                Text("\(hours)").font(.title2.weight(.semibold)).monospacedDigit().frame(minWidth: 30)
                round("plus", "Flere timer", hours < place.maxHours) { place.charge(hours: hours + 1) }
            }
            // Kun for dem, der har skrevet batteriets størrelse ind under Steder
            if place.hasBattery { BatteryBar(place: $place) }
            Divider().overlay(.white.opacity(0.2))
            HStack {
                Text("Færdig senest").font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Button { picking = true } label: {
                    HStack(spacing: 6) {
                        Text(place.deadline(at: s.date).map { "\(dayNameLong($0, from: s.date).capFirst) kl. \(two(dk.component(.hour, from: $0)))" } ?? "Når som helst")
                        Image(systemName: "chevron.down").font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(ink).lineLimit(1).fixedSize()
                    .padding(.horizontal, 14).frame(minHeight: 36).background(.white.opacity(0.92), in: Capsule())
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $picking) { DeadlineSheet(s: s, deadline: Binding(get: { place.deadline(at: s.date) }, set: { place.deadline = $0 }), clock: $clock) }
                .accessibilityIdentifier("frist")
            }
        }
        .sensoryFeedback(.selection, trigger: hours)
    }

    /// Mørk skrift på de hvide knapper. Hvidt er kun brugt til det, man kan trykke på
    let ink = Color(red: 0.10, green: 0.25, blue: 0.20)
    func round(_ symbol: String, _ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.bold)).foregroundStyle(ink)
                .frame(width: 38, height: 38).background(.white.opacity(0.92), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(!on).opacity(on ? 1 : 0.4)
        .accessibilityLabel(name).accessibilityValue("\(hours)")
    }
}

/// Batteriet som en lysende streg i samme stil som kurven, med to prikker at trække i: batteriet nu og målet.
/// Det er en anden måde at vælge ladetimer på. Minus og plus flytter målet, og prikkerne ændrer timerne
struct BatteryBar: View {
    @Binding var place: Place
    private let height = 52.0, line = 15.0, thick = 6.0  // line = stregens midte

    /// Kurvens fire farver brugt på batteriet: rød til og med 10 %, orange, gul, og grøn fra 80 %
    static let scale: [(percent: Double, price: Double)] = [(10, 3.6), (35, 2.6), (55, 1.4), (80, 0.5)]
    func tone(_ percent: Double) -> Color {
        let p = min(80, max(10, percent)), i = Self.scale.lastIndex { $0.percent <= p } ?? 0
        guard i + 1 < Self.scale.count else { return barColor(Self.scale[i].price) }
        let a = Self.scale[i], b = Self.scale[i + 1]
        return barColor(a.price + (b.price - a.price) * (p - a.percent) / (b.percent - a.percent))
    }

    var body: some View {
        let a = place.from ?? 0, b = place.to ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Batteri").font(.body.weight(.medium))
                Spacer(minLength: 8)
                Text("+\(whole(b - a)) %").font(.headline).monospacedDigit().accessibilityIdentifier("batteri-tal")
                    .accessibilityLabel("Fra \(whole(a)) til \(whole(b)) procent")
            }
            if place.fromSet != true {
                Text("Træk den venstre prik hen, hvor bilens batteri er nu.").font(.footnote).opacity(0.75).accessibilityIdentifier("gaet")
            }
            GeometryReader { g in
                let w = Double(g.size.width), x = w * a / 100, y = w * b / 100
                // Tegnes som kurven: først en sløret, bred streg og så en skarp. Lærredet er større end stregen, så gløden ikke bliver skåret af
                Canvas { c, _ in
                    c.translateBy(x: 24, y: 24)
                    func stroke(_ c: GraphicsContext, _ from: Double, _ to: Double, _ paint: GraphicsContext.Shading, _ width: Double) {
                        c.stroke(Path { $0.move(to: CGPoint(x: from, y: line)); $0.addLine(to: CGPoint(x: to, y: line)) }, with: paint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    }
                    stroke(c, 0, w, .color(.white.opacity(0.16)), thick)
                    if x > 0 { stroke(c, 0, x, .color(.white.opacity(0.4)), thick) }
                    // Hele stregen har sin faste farve, og kun det stykke, der bliver ladet, lyser
                    let paint = GraphicsContext.Shading.linearGradient(Gradient(stops: Self.scale.map { .init(color: barColor($0.price), location: $0.percent / 100) }),
                                                                       startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
                    c.drawLayer { g in
                        g.addFilter(.blur(radius: 7))
                        stroke(g, x, y, paint, thick * 2.6)
                    }
                    stroke(c, x, y, paint, thick)
                }
                .frame(width: w + 48, height: height + 48).offset(x: -24, y: -24)
                .allowsHitTesting(false).accessibilityHidden(true)
                // Står prikkerne tæt, rykker tallene fra hinanden, så de stadig kan læses
                let apart = 80.0, push = max(0, apart - (y - x)) / 2
                let left = min(w - 42 - apart, max(28, x - push)), right = max(left + apart, min(w - 42, y + push))
                label(place.fromSet == true ? "Nu" : "Nu ca.", a, left); label("Lad til", b, right)
                // Trykfladerne vender væk fra hinanden, så man rammer den rigtige prik
                handle("Batteri nu", "batteri-nu", a, .trailing, w) { move(from: $0) }.offset(x: x - 33)
                handle("Lad op til", "batteri-til", b, .leading, w) { move(to: $0) }.offset(x: y - 11)
            }
            .frame(height: height)
            .coordinateSpace(.named("batteri"))
        }
    }

    func label(_ word: String, _ v: Double, _ x: Double) -> some View {
        (Text(word + " ").foregroundStyle(.white.opacity(0.7)) + Text("\(whole(v)) %").fontWeight(.semibold)).font(.footnote).monospacedDigit().fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.large).position(x: x, y: height - 8).accessibilityHidden(true)
    }

    /// Spring på 5 %. Der er altid mindst 5 % mellem prikkerne
    func move(from v: Double) { place.fromSet = true; set(max(0, min((place.to ?? 100) - 5, step(v))), place.to ?? 100) }
    func move(to v: Double) { set(place.from ?? 0, min(100, max((place.from ?? 0) + 5, step(v)))) }
    func step(_ v: Double) -> Double { (v / 5).rounded() * 5 }
    func set(_ a: Double, _ b: Double) {
        if a != place.from || b != place.to { place.charge(from: a, to: b) }
    }

    func handle(_ name: String, _ id: String, _ value: Double, _ side: Alignment, _ width: Double, _ change: @escaping (Double) -> Void) -> some View {
        Circle().fill(.white).frame(width: 20, height: 20)
            .background { Circle().fill(tone(value).opacity(0.5)).frame(width: 34, height: 34).blur(radius: 2) }  // glorien, som ved prikken på kurven
            .frame(width: 22)
            .frame(width: 44, height: 44, alignment: side)
            .contentShape(Rectangle())
            // Skal vinde over at rulle siden og at stryge til det næste sted
            .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("batteri")).onChanged { change(Double($0.location.x) / max(1, width) * 100) })
            .offset(y: line - 22)
            .accessibilityElement().accessibilityLabel(name).accessibilityValue("\(whole(value)) procent").accessibilityIdentifier(id)
            .accessibilityAdjustableAction { d in
                if d == .increment { change(value + 5) } else if d == .decrement { change(value - 5) }
            }
    }
}

/// Pris time for time som søjler, man kan rulle i. Samme tegning som på hjemmesiden: farven viser prisen, og den tynde streg viser usikkerheden
struct GraphCard: View {
    let s: Snapshot
    /// En periode valgt i tabellen nedenunder. Forsvinder, når man trykker på en time i grafen
    @Binding var focus: Focus?
    /// Den valgte time. Bliver stående, til man trykker på en anden
    @State var picked: Date? = Demo.value("-time").flatMap(Double.init).map { Date.now.addingTimeInterval($0 * 3600) }

    /// Vis ugen som felter i stedet for en kurve. Valget huskes
    @AppStorage("ugevisning") var week = false

    // Mål i punkter. bar er bredden af en time. Kurven ligger mellem top og bottom, og derunder er der klokkeslæt og dage
    // Grafen begynder altid med hele ugen. Spred fingrene for at komme tæt på, og knib sammen for at se hele ugen igen
    @State var zoomed: CGFloat = 0  // bredden, man selv har valgt. 0 er hele ugen
    @State var wide: CGFloat = 300  // grafens plads på skærmen
    @State var pinch: (bar: CGFloat, hour: Int, place: CGFloat)?  // ved knibets begyndelse: bredden, timen under fingrene og dens plads på skærmen
    @State var spot = Spot()
    final class Spot { var left: CGFloat = 0 }  // hvor langt der er rullet. En klasse, så rulning ikke tegner alt forfra
    var bar: CGFloat { max(wide / CGFloat(max(1, s.hours.count)), min(18, zoomed)) }
    @Environment(\.horizontalSizeClass) var width
    let top: CGFloat = 24
    var bottom: CGFloat { width == .regular ? 290 : 178 }  // højere på iPad, hvor der er plads
    var height: CGFloat { bottom + 56 }

    var body: some View {
        let chosen = focus.map { f in s.hours.filter { $0.start >= f.start && $0.start < f.end } } ?? []
        let hour = chosen.isEmpty ? picked.flatMap { t in s.hours.last { $0.start <= t } } : nil
        // Har man ikke selv valgt noget, viser kurven det tidspunkt, der er foreslået øverst
        let advice = s.best.map { b in s.hours.filter { $0.start >= b.hour && $0.start < b.end } } ?? []
        let high = max(1, s.hours.map(\.hi).max()! * 1.04), low = min(0, s.hours.map(\.lo).min()!)
        let step = [0.25, 0.5, 1, 2, 5].first { (high - low) / $0 <= 5 } ?? 10
        let lines = Array(stride(from: (low / step).rounded(.up) * step, through: high, by: step))
        let y = { (price: Double) in bottom - CGFloat((price - low) / (high - low)) * (bottom - top) }
        Card(title: "Pris time for time i kr/kWh", symbol: "chart.xyaxis.line") {
            Picker("Visning", selection: $week) { Text("Graf").tag(false); Text("7 dage").tag(true) }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 1) {
                if !chosen.isEmpty {
                    Text("\(kr(mean(chosen, \.price))) kr/kWh").font(.title3.weight(.semibold))
                    Text(focusText(chosen)).font(.footnote).opacity(0.75)
                } else if let h = hour {
                    Text("\(kr(h.price)) kr/kWh").font(.title3.weight(.semibold))
                    Text("\(dayNameLong(h.start, from: s.date).capFirst) kl. \(two(h.hour)), " + (h.known ? "kendt pris" : "prognose, sandsynligvis \(kr(h.lo))–\(kr(h.hi))") + (h.risk ? ". Risiko for over 4 kr" : "")).font(.footnote).opacity(0.75)
                } else if let b = s.best {
                    Text("\(kr(b.price)) kr/kWh").font(.title3.weight(.semibold))
                    let t = (s.place.hasCar ? "Bedste ladetid" : "Billigst") + ", \(dayNameLong(b.start, from: s.date)) kl. \(b.span)"
                    // Den længste udgave, der er plads til
                    ViewThatFits(in: .horizontal) {
                        Text(t + ". Zoom ind med to fingre.")
                        Text("\(dayNameLong(b.start, from: s.date).capFirst) kl. \(b.span). Zoom ind med to fingre.")
                        Text(t)
                    }.font(.footnote).opacity(0.75)
                } else {
                    Text("Tryk på en time").font(.title3.weight(.semibold))
                    Text("for at se prisen og usikkerheden").font(.footnote).opacity(0.75)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)  // altid to linjer, så grafen ikke hopper, når man vælger en time
            if week {
                WeekGrid(s: s, hour: hour, chosen: chosen) { focus = nil; picked = $0 }
            } else {
                HStack(alignment: .top, spacing: 6) {
                    // Prisaksen bliver stående, når man ruller
                    ZStack(alignment: .topTrailing) {
                        ForEach(lines, id: \.self) { v in Text(kr(v)).font(.caption2).opacity(0.7).frame(height: 14).offset(y: y(v) - 7) }
                    }
                    .frame(height: height, alignment: .top)
                    ScrollViewReader { scroll in
                        ScrollView(.horizontal, showsIndicators: false) {
                            Canvas { c, size in draw(c, size, lines, y, hour, chosen) }
                                .frame(width: CGFloat(s.hours.count) * bar, height: height)
                                // Usynlige mærker, ét pr. time, så grafen kan rulle hen til en periode
                                .background { HStack(spacing: 0) { ForEach(s.hours) { h in Color.clear.frame(width: bar).id(h.id) } } }
                                .background {
                                    GeometryReader { g in
                                        let left = g.frame(in: .named("rul")).minX
                                        Color.clear.onAppear { spot.left = left }.onChange(of: left) { _, v in spot.left = v }
                                    }
                                }
                                .contentShape(Rectangle())
                                .simultaneousGesture(MagnifyGesture(minimumScaleDelta: 0.02)
                                    .onChanged { g in
                                        if pinch == nil {
                                            let i = min(max(0, Int(g.startLocation.x / bar)), s.hours.count - 1)
                                            pinch = (bar, i, min(1, max(0, (g.startLocation.x + spot.left) / wide)))
                                        }
                                        guard let p = pinch else { return }
                                        zoomed = min(18, p.bar * g.magnification)
                                        scroll.scrollTo(s.hours[p.hour].id, anchor: UnitPoint(x: p.place, y: 0))  // timen bliver under fingrene
                                    }
                                    .onEnded { _ in pinch = nil })
                                .onTapGesture { p in
                                    focus = nil
                                    picked = s.hours[min(max(0, Int(p.x / bar)), s.hours.count - 1)].start
                                }
                        }
                        .coordinateSpace(.named("rul"))
                        .background { GeometryReader { g in Color.clear.onAppear { wide = g.size.width }.onChange(of: g.size.width) { _, v in wide = v } } }
                        .onChange(of: focus?.id) { withAnimation { jump(scroll, chosen) } }
                        .onChange(of: s.best?.hour) { withAnimation { jump(scroll, advice) } }
                        .onChange(of: s.place.hours) { withAnimation { jump(scroll, advice) } }
                        .onAppear { jump(scroll, chosen.isEmpty ? hour.map { [$0] } ?? advice : chosen) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Graf over elprisen time for time").accessibilityHint("Zoom ind med to fingre").accessibilityIdentifier("graf")
                }
            }
            HStack(spacing: 12) {
                // Farverne har faste priser, så grøn altid er billigt, også når resten af ugen er dyr
                HStack(spacing: 5) {
                    Text("0,5").opacity(0.8)
                    Capsule().fill(LinearGradient(stops: [0.5, 1.4, 2.6, 3.6].map { .init(color: barColor($0), location: ($0 - 0.5) / 3.1) }, startPoint: .leading, endPoint: .trailing)).frame(width: 36, height: 8)
                    Text("3,6 kr").opacity(0.8)
                }
                .fixedSize()
                if !week { key("Usikkerhed") { RoundedRectangle(cornerRadius: 3).fill(barColor(1.4).opacity(0.35)).frame(width: 14, height: 12) } }
                key(s.place.hasCar ? "Bedste ladetid" : "Billigst") {
                    if week {
                        RoundedRectangle(cornerRadius: 3).stroke(.white, lineWidth: 1.5).frame(width: 9, height: 12)
                    } else {
                        Image(systemName: "bolt.fill").foregroundStyle(BOLT)
                    }
                }
                if week, hour != nil || !chosen.isEmpty {
                    key("Valgt") { RoundedRectangle(cornerRadius: 3).fill(barColor(1.4)).stroke(CHOSEN, lineWidth: 2).frame(width: 9, height: 12) }
                }
            }
            .font(.caption).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.large).accessibilityHidden(true)  // samme størrelse på alle tre, så de kan stå på én linje
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill").labelStyle(Tight()).font(.footnote).foregroundStyle(.yellow)
                    .accessibilityIdentifier("fare")
            }
        }
        .sensoryFeedback(.selection, trigger: hour?.id)
        // Et nyt råd nulstiller det, man selv havde valgt, så kurven og kortet øverst altid viser det samme
        .onChange(of: s.best?.hour) { focus = nil; picked = nil }
        .onChange(of: s.place.hours) { focus = nil; picked = nil }
    }

    /// Ruller grafen hen til den valgte periode, med lidt luft foran, så man kan se timerne før
    func jump(_ scroll: ScrollViewProxy, _ chosen: [Hour]) {
        guard let first = chosen.first, let i = s.hours.firstIndex(where: { $0.id == first.id }) else { return }
        scroll.scrollTo(s.hours[max(0, i - 2)].id, anchor: .leading)
    }

    /// Kun når der er risiko. Højst to perioder, så linjen bliver kort
    var warning: String? {
        let b = s.riskBlocks.map { r in
            "\(dayNameLong(s.hours[r.lowerBound].start, from: s.date)) kl. \(two(s.hours[r.lowerBound].hour))–\(two(s.hours[r.upperBound].hour + 1))"
        }
        if b.isEmpty { return nil }
        return "Risiko for over 4 kr " + b.prefix(2).joined(separator: " og ") + (b.count > 2 ? " og senere på ugen" : "") + ". Cirka hver anden advarsel holder stik."
    }
    /// Teksten over grafen, når en periode er valgt i tabellen
    func focusText(_ h: [Hour]) -> String {
        let name = dayNameLong(h[0].start, from: s.date).capFirst, end = h.last!.hour + 1
        return "\(name) kl. \(two(h[0].hour))–\(two(end)), " + (h.allSatisfy(\.known) ? "kendt pris" : "prognose, sandsynligvis \(kr(mean(h, \.lo)))–\(kr(mean(h, \.hi)))")
    }
    func mean(_ h: [Hour], _ k: KeyPath<Hour, Double>) -> Double { h.map { $0[keyPath: k] }.reduce(0, +) / Double(h.count) }

    /// Tegner det hele i stil med appens ikon: en lysende kurve, der skifter farve med prisen, og et lyn over det billigste. x = timens nummer gange bredden
    func draw(_ c: GraphicsContext, _ size: CGSize, _ lines: [Double], _ y: (Double) -> CGFloat, _ hour: Hour?, _ chosen: [Hour]) {
        let x = { (i: Int) in CGFloat(i) * bar }
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ opacity: Double, _ width: CGFloat = 1, dash: [CGFloat] = []) {
            c.stroke(Path { $0.move(to: CGPoint(x: x1, y: y1)); $0.addLine(to: CGPoint(x: x2, y: y2)) }, with: .color(.white.opacity(opacity)), style: StrokeStyle(lineWidth: width, dash: dash))
        }
        func text(_ t: String, _ x: CGFloat, _ y: CGFloat, bold: Bool = false, opacity: Double = 0.75, anchor: UnitPoint = .leading) {
            c.draw(Text(t).font(.system(size: 11, weight: bold ? .semibold : .regular)).foregroundStyle(.white.opacity(opacity)), at: CGPoint(x: x, y: y), anchor: anchor)
        }
        // Bagest: vandrette streger og feltet med det bedste tidspunkt
        for v in lines { line(0, y(v), size.width, y(v), v == 0 ? 0.3 : 0.12) }
        if let b = s.best, let i = s.hours.firstIndex(where: { $0.start >= b.hour }) {
            let n = s.hours.filter { $0.start >= b.hour && $0.start < b.end }.count
            c.fill(Path(roundedRect: CGRect(x: x(i), y: top, width: CGFloat(n) * bar, height: bottom - top), cornerRadius: 5), with: .color(.white.opacity(0.14)))
        }
        // Jo smallere timerne er, jo færre tekster er der plads til
        let every = [6, 12].first { CGFloat($0) * bar >= 30 }, day = 24 * bar, thick: CGFloat = bar < 5 ? 2.4 : 3.4
        for (i, h) in s.hours.enumerated() {
            if h.id == hour?.id { c.fill(Path(CGRect(x: x(i), y: top, width: bar, height: bottom - top)), with: .color(.white.opacity(0.35))) }
            // Klokkeslæt hver sjette time, og dagen under midnat
            if let every, h.hour % every == 0 {
                line(x(i), bottom, x(i), bottom + 5, 0.5)
                text(two(h.hour), h.hour == 0 ? x(i) + 3 : x(i), bottom + 14, anchor: h.hour == 0 || i == 0 ? .leading : .center)
            }
            if h.hour == 0 { line(x(i), top, x(i), height, 0.2) }
            if h.hour == 0 || (i == 0 && CGFloat(24 - h.hour) * bar > 88) {
                text(day < 80 ? dayName(h.start, from: s.date, short: true).capFirst : dayNameLong(h.start, from: s.date).capFirst, x(i) + 3, bottom + 31, bold: true, opacity: 1)
                if day >= 70 { text(h.known ? "Kendt pris" : "Prognose", x(i) + 3, bottom + 46) }
            }
        }
        // Kurven går gennem midten af hver time. Farven følger højden, altså prisen
        let mid = { (i: Int) in x(i) + bar / 2 }
        func points(_ r: Range<Int>, _ k: KeyPath<Hour, Double>) -> [CGPoint] { r.map { CGPoint(x: mid($0), y: y(s.hours[$0][keyPath: k])) } }
        func colors(_ opacity: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [3.6, 2.6, 1.4, 0.5].map { .init(color: barColor($0).opacity(opacity), location: (3.6 - $0) / 3.1) }),
                            startPoint: CGPoint(x: 0, y: y(3.6)), endPoint: CGPoint(x: 0, y: y(0.5)))
        }
        // Usikkerheden er en blød flade, der begynder ved den sidst kendte pris
        if let i = s.hours.firstIndex(where: { !$0.known }) {
            let r = max(0, i - 1)..<s.hours.count
            var band = curve(points(r, \.hi))
            band.addPath(curve(points(r, \.lo).reversed()), joined: true)
            band.closeSubpath()
            c.fill(band, with: colors(0.24))
        }
        let all = points(0..<s.hours.count, \.price)
        let path = curve([CGPoint(x: 0, y: all[0].y)] + all + [CGPoint(x: size.width, y: all.last!.y)])
        c.drawLayer { g in
            g.addFilter(.blur(radius: 5))
            g.stroke(path, with: colors(0.8), lineWidth: thick * 2)
        }
        c.stroke(path, with: colors(1), style: StrokeStyle(lineWidth: thick, lineCap: .round, lineJoin: .round))
        func dot(_ p: CGPoint) {
            c.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(barColor(0.5).opacity(0.35)))
            c.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(.white))
        }
        // De bedste timer er hvide, og lynet står over den billigste
        if let b = s.best, let i = s.hours.firstIndex(where: { $0.start >= b.hour }) {
            let r = i..<(s.hours.firstIndex { $0.start >= b.end } ?? s.hours.count)
            c.stroke(curve(points(r, \.price)), with: .color(.white), style: StrokeStyle(lineWidth: thick, lineCap: .round))
            let p = all[r.min { s.hours[$0].price < s.hours[$1].price }!]
            dot(p)
            c.draw(Text(Image(systemName: "bolt.fill")).font(.system(size: 19)).foregroundStyle(BOLT), at: CGPoint(x: p.x, y: max(top + 10, p.y - 25)))
        }
        if let h = hour, let i = s.hours.firstIndex(where: { $0.id == h.id }) { dot(all[i]) }
        // Perioden, der er valgt i tabellen, får en hvid ramme
        if let f = chosen.first, let i = s.hours.firstIndex(where: { $0.id == f.id }) {
            let box = Path(roundedRect: CGRect(x: x(i) + 0.75, y: top, width: CGFloat(chosen.count) * bar - 1.5, height: bottom - top), cornerRadius: 5)
            c.fill(box, with: .color(.white.opacity(0.12)))
            c.stroke(box, with: .color(.white), lineWidth: 1.5)
        }
        // Her holder de kendte priser op, og prognosen begynder
        if let i = s.hours.firstIndex(where: { !$0.known }), i > 0 {
            line(x(i), 2, x(i), bottom, 0.8, 1.5, dash: [4, 3])
            text("Prognose", x(i) + 6, 9, bold: true, opacity: 0.9)
        }
        // En gul trekant over hver periode med risiko for meget høje priser
        for b in s.riskBlocks {
            let mark = c.resolve(Text(Image(systemName: "exclamationmark.triangle.fill")).font(.system(size: 17)).foregroundStyle(.yellow))
            let highest = s.hours[b].map(\.hi).max()!
            let middle = (x(b.lowerBound) + x(b.upperBound + 1)) / 2
            // Ordet "Prognose" står øverst til højre for den stiplede streg. Dér skal trekanten ned under ordet
            let word = s.hours.firstIndex { !$0.known }.map { $0 > 0 && middle > x($0) - 10 && middle < x($0) + 72 } ?? false
            c.draw(mark, at: CGPoint(x: middle, y: max(word ? 26 : 9, y(highest) - 11)))
        }
    }

    func key(_ text: String, @ViewBuilder _ mark: () -> some View) -> some View {
        HStack(spacing: 5) { mark(); Text(text).opacity(0.8) }
    }
}

/// Hele ugen på én gang, som på hjemmesiden: en række pr. dag og et felt pr. time. Den stiplede streg er der, hvor prognosen begynder
/// "Færdig senest": ét hjul til dagen og ét til klokkeslættet, som i iPhones ur. Rådet øverst følger med, mens man drejer
struct DeadlineSheet: View {
    let s: Snapshot
    @Binding var deadline: Date?
    @Binding var clock: Int
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let days = Set(s.hours.dropFirst().map { dk.startOfDay(for: $0.start) }).sorted()
        VStack(spacing: 6) {
            Text("Færdig senest").font(.headline).padding(.top, 22)
            VStack(spacing: 2) {
                if let b = s.best {
                    Text("\(s.place.hasCar ? "Lad" : "Billigst") \(dayNameLong(b.start, from: s.date)) kl. \(b.span)").font(.title3.weight(.semibold))
                    Text("\(b.known ? "" : "ca. ")" + (s.place.hasCar ? "\(whole(b.price * s.place.kwh)) kr, " : "") + "\(kr(b.price)) kr/kWh").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("Kan ikke nås").font(.title3.weight(.semibold))
                    Text("Vælg et senere tidspunkt eller færre timer.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.green).accessibilityElement(children: .combine).accessibilityIdentifier("frist-raad")
            HStack(spacing: 0) {
                Picker("Dag", selection: Binding(get: { deadline.map { dk.startOfDay(for: $0) } }, set: { set($0, clock) })) {
                    Text("Når som helst").tag(Date?.none)
                    ForEach(days, id: \.self) { Text(dayNameLong($0, from: s.date).capFirst).tag(Date?.some($0)) }
                }
                Picker("Klokkeslæt", selection: Binding(get: { deadline.map { dk.component(.hour, from: $0) } ?? clock }, set: { clock = $0; if let d = deadline { set(dk.startOfDay(for: d), $0) } })) {
                    ForEach(0..<24, id: \.self) { Text("kl. \(two($0))").tag($0) }
                }
                .disabled(deadline == nil).opacity(deadline == nil ? 0.3 : 1)
            }
            .pickerStyle(.wheel).lineLimit(1).minimumScaleFactor(0.8)
            Button { dismiss() } label: { Text("OK").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 34) }
                .buttonStyle(.borderedProminent).tint(.green).accessibilityIdentifier("frist-ok")
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
        .presentationDetents([.height(430)]).presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    /// Dagen, man har valgt, bliver altid stående. Er klokkeslættet passeret i dag, vælges det første, bilen kan nå, og rækker prognosen
    /// ikke så langt, den sidste time. clock husker det, man selv valgte, til de andre dage
    func set(_ day: Date?, _ hour: Int) {
        guard let day else { deadline = nil; return }
        let times = s.hours.dropFirst().map(\.start).filter { dk.isDate($0, inSameDayAs: day) }
        let ready = s.date.addingTimeInterval(Double(s.place.hours) * 3600)
        deadline = times.first { dk.component(.hour, from: $0) == hour }
            ?? (dk.isDate(day, inSameDayAs: s.date) ? times.first { $0 >= ready } : nil) ?? times.last
    }
}

let CHOSEN = Color(red: 0.05, green: 0.10, blue: 0.22)  // den valgte time i ugen

struct WeekGrid: View {
    let s: Snapshot, hour: Hour?, chosen: [Hour]
    let pick: (Date) -> Void
    let label: CGFloat = 54, head: CGFloat = 18, row: CGFloat = 27, gap: CGFloat = 2

    var body: some View {
        let days = Dictionary(grouping: s.hours) { dk.startOfDay(for: $0.start) }.sorted { $0.key < $1.key }
        GeometryReader { g in
            let w = (g.size.width - label) / 24
            Canvas { c, size in draw(c, size, days.map(\.value), w) }
                .contentShape(Rectangle())
                .onTapGesture { p in
                    let d = Int((p.y - head) / row), t = Int((p.x - label) / w)
                    if p.y >= head, p.x >= label, d < days.count, let h = days[d].value.first(where: { $0.hour == t }) { pick(h.start) }
                }
        }
        .frame(height: head + CGFloat(days.count) * row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ugens priser time for time").accessibilityIdentifier("uge")
    }

    func draw(_ c: GraphicsContext, _ size: CGSize, _ days: [[Hour]], _ w: CGFloat) {
        func text(_ t: String, _ x: CGFloat, _ y: CGFloat) {
            c.draw(Text(t).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75)), at: CGPoint(x: x, y: y), anchor: .leading)
        }
        for t in stride(from: 0, to: 24, by: 6) { text(two(t), label + CGFloat(t) * w, 7) }
        for (d, hours) in days.enumerated() {
            let top = head + CGFloat(d) * row
            text(dayName(hours[0].start, from: s.date, short: true).capFirst.replacingOccurrences(of: ".", with: "") + (dk.isDate(hours[0].start, inSameDayAs: s.date) ? "" : " \(dk.component(.day, from: hours[0].start))"), 0, top + row / 2)
            for h in hours {
                let box = Path(roundedRect: CGRect(x: label + CGFloat(h.hour) * w + gap / 2, y: top + gap / 2, width: w - gap, height: row - gap), cornerRadius: 2.5)
                c.fill(box, with: .color(barColor(h.price)))
                let best = s.best.map { $0.hour <= h.start && h.start < $0.end } ?? false
                let marked = h.id == hour?.id || chosen.contains { $0.id == h.id }
                // Hvid ramme er altid rådet. Det, man selv har valgt, får en mørk ramme, så de to ikke kan forveksles
                if best { c.stroke(box, with: .color(.white), lineWidth: 1.8) }
                if marked { c.stroke(Path(roundedRect: box.boundingRect.insetBy(dx: best ? 2 : 0.8, dy: best ? 2 : 0.8), cornerRadius: 2), with: .color(CHOSEN), lineWidth: 2.4) }
                if h.risk { c.draw(Text(Image(systemName: "exclamationmark.triangle.fill")).font(.system(size: 9)).foregroundStyle(.white), at: CGPoint(x: label + (CGFloat(h.hour) + 0.5) * w, y: top + row / 2)) }
            }
        }
        if let d = days.firstIndex(where: { !$0[0].known }), d > 0 {
            let y = head + CGFloat(d) * row
            c.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }
}

/// Stregen over en dag i en liste. Den første dag og den første dag med prognose får en overskrift, så man kan se,
/// hvad der er kendt. Den stiplede streg er den samme som i grafen
struct Separator: View {
    let known: Bool, first: Bool, change: Bool
    var body: some View {
        if change && !first { Line().stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])).frame(height: 1) }
        if first || change {
            Text(known ? "Kendt pris" : "Prognose").font(.caption.weight(.semibold)).opacity(0.7)
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader).padding(.top, first ? 0 : 10)
        } else {
            Divider().overlay(.white.opacity(0.15))
        }
    }
    struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// Den billigste periode hver dag i hele ugen, som på hjemmesiden. Bruger de timer, der er valgt øverst, men ikke fristen
struct DailyCard: View {
    let s: Snapshot
    let open: (Window) -> Void
    var body: some View {
        if !s.daily.isEmpty {
            let car = s.place.hasCar, kwh = s.place.kwh
            Card(title: "Bedste periode hver dag", symbol: s.place.bestSymbol) {
                Text((car ? "Dagen er den, bilen er klar til. Prisen er for ca. \(whole(kwh)) kWh. " : "") + "Tryk på en dag for at se den i grafen." + (s.place.deadline(at: s.date) == nil ? "" : " Fristen gælder kun rådet øverst.")).font(.footnote).opacity(0.7)
                VStack(spacing: 0) {
                    ForEach(s.daily, id: \.start) { w in
                        let best = w.start == s.best?.start
                        Separator(known: w.known, first: w.start == s.daily[0].start, change: w.start == s.daily.first { !$0.known }?.start)
                        Button { open(w) } label: { HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(dayName(w.ready, from: s.date, short: true).capFirst).font(.body.weight(.semibold))
                                Text(shortDate(w.ready)).font(.caption).opacity(0.75)
                            }
                            .frame(width: 58, alignment: .leading)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("kl. \(w.span)")
                                // Begynder den aftenen før, skal man kunne se det
                                if !dk.isDate(w.start, inSameDayAs: w.ready) { Text("fra \(dayName(w.start, from: s.date, short: true))").font(.caption).opacity(0.75) }
                            }
                            // Ugens bedste får samme symbol som øverst
                            if best { Image(systemName: s.place.bestSymbol).font(.footnote) }
                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(kr(w.price)) \(Text("kr/kWh").font(.caption).fontWeight(.regular))").font(.body.weight(.semibold))
                                Text(detail(w, kwh)).font(.caption).opacity(0.75)
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.vertical, 7).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bedst-\(s.daily.firstIndex { $0.start == w.start } ?? 0)")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Klar \(dayNameLong(w.ready, from: s.date)), fra \(dayNameLong(w.start, from: s.date)) klokken \(w.span): \(kr(w.price)) kroner pr. kilowatttime, \(detail(w, kwh))" + (w.known ? ", kendt pris" : ", prognose") + (best ? ", bedst i ugen" : ""))
                        .accessibilityHint("Vises i grafen")
                    }
                }
            }
        }
    }

    /// Den samlede pris for opladningen. Hvor meget en prognose kan svinge, står over kurven, når man trykker på dagen
    func detail(_ w: Window, _ kwh: Double) -> String {
        guard s.place.hasCar else { return w.known ? "kendt pris" : "prognose" }
        return (w.known ? "" : "ca. ") + "\(whole(w.price * kwh)) kr i alt"
    }
}

/// Startvalg til skærmbilleder i simulatoren, fx "-rul graf" eller "-time 30"
enum Demo {
    static func has(_ a: String) -> Bool { ProcessInfo.processInfo.arguments.contains(a) }
    /// "-kl 3" viser appen, som den ser ud næste gang klokken er 3. Kun til billederne i App Store
    static var now: Date { value("-kl").flatMap(Int.init).flatMap { dk.nextDate(after: .now, matching: DateComponents(hour: $0), matchingPolicy: .nextTime) } ?? .now }
    static func value(_ a: String) -> String? {
        let v = ProcessInfo.processInfo.arguments
        return v.firstIndex(of: a).flatMap { $0 + 1 < v.count ? v[$0 + 1] : nil }
    }
}

private extension Forecast {
    /// Prognosen med to opdigtede perioder med risiko for høje priser. Kun til skærmbilleder
    var expensive: Forecast {
        var a = areas
        for k in a.keys {
            let rows = a[k]!.rows.map { r -> [Double] in
                let t = Date(timeIntervalSince1970: r[0]), h = dk.component(.hour, from: t), d = t.timeIntervalSinceNow / 86400
                guard r[4] == 0, (16..<20).contains(h), d > 1.5, d < 3.5 else { return r }
                return [r[0], 2.9, 2.0, 3.6, 0, 1]
            }
            a[k] = Area(rows: rows, review: a[k]!.review, active: a[k]!.active)
        }
        return Forecast(updated: updated, areas: a, fees: fees, grids: grids, status: status)
    }
}
