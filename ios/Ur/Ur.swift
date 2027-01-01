// Ladetid på Apple Watch: prisen nu og det bedste tidspunkt, det næste døgn som kurve og den bedste periode hver dag.
// Steder, batteri og ladetimer vælges på telefonen. Regnestykket er det samme, se Faelles/Priser.swift.
import SwiftUI
import WatchConnectivity
import WidgetKit

@main
struct UrApp: App {
    var body: some Scene { WindowGroup { UrForside() } }
}

/// Stederne fra telefonen. Gemmes på uret, så det også virker, når telefonen er væk
final class UrSteder: NSObject, ObservableObject, WCSessionDelegate {
    static let demo = ProcessInfo.processInfo.arguments.contains("-demo")
    @Published var saved: SavedPlaces?

    override init() {
        super.init()
        if Self.demo {  // til skærmbilleder
            var p = Place(); p.battery = 75; p.fitBattery(old: nil)
            saved = SavedPlaces(list: [p, Place(name: "Sommerhus", grid: "5790000705184")], current: p.id, welcomed: true)
            return
        }
        saved = SavedPlaces.load()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    private func take(_ c: [String: Any]) {
        guard let d = c["steder"] as? Data, let s = try? JSONDecoder().decode(SavedPlaces.self, from: d), !s.list.isEmpty else { return }
        DispatchQueue.main.async { [s] in
            var s = s
            if let own = self.saved?.current, s.list.contains(where: { $0.id == own }) { s.current = own }  // behold det sted, der er valgt på uret
            guard s.list != self.saved?.list || s.current != self.saved?.current else { return }
            s.save(); self.saved = s
            WidgetCenter.shared.reloadAllTimelines()  // urskiven skal følge med
        }
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { take(session.receivedApplicationContext) }
    func session(_ session: WCSession, didReceiveApplicationContext c: [String: Any]) { take(c) }

    /// Skift sted på uret. Telefonen bliver ved sit eget valg
    func next() {
        guard var s = saved, let i = s.list.firstIndex(where: { $0.id == s.current }) ?? s.list.indices.first else { return }
        s.current = s.list[(i + 1) % s.list.count].id
        saved = s
        if !Self.demo { s.save(); WidgetCenter.shared.reloadAllTimelines() }
    }
}

struct UrForside: View {
    @Environment(\.scenePhase) var phase
    @StateObject var places = UrSteder()
    @State var forecast: Forecast? = Store.saved
    @State var failed = false
    @State var now = Date.now
    @State var page = ProcessInfo.processInfo.arguments.contains("-side2") ? 1 : ProcessInfo.processInfo.arguments.contains("-side3") ? 2 : 0

    var body: some View {
        Group {
            if let list = places.saved?.list, let place = list.first(where: { $0.id == places.saved?.current }) ?? list.first {
                // Er prognosen blevet gammel, skal uret hellere sige det end vise en forkert pris
                if let f = forecast, let s = Snapshot(f, place: place, at: now), s.hours.count > 12 {
                    pages(s, several: list.count > 1)
                } else if failed || forecast != nil {
                    VStack(spacing: 8) {
                        Image(systemName: "wifi.slash").font(.title2)
                        Text("Ingen aktuelle priser")
                        Button("Prøv igen") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "bolt.circle.fill").font(.largeTitle).foregroundStyle(.green)
                    Text("Åbn Ladetid på din iPhone, og vælg dit sted").multilineTextAlignment(.center)
                }
            }
        }
        .monospacedDigit()
        .task { await load() }
        .onChange(of: phase) { _, p in if p == .active { Task { await load() } } }
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { t in
            if !dk.isDate(t, equalTo: now, toGranularity: .hour) { now = t }
        }
    }

    func load() async {
        now = .now
        let f = await Store.load()
        if let f { forecast = f }
        failed = f == nil
    }

    /// Drej på kronen for at skifte side
    func pages(_ s: Snapshot, several: Bool) -> some View {
        TabView(selection: $page) {
            first(s, several).containerBackground(Level(s.now).sky[0].gradient, for: .tabView).tag(0)
            UrKurve(s: s).containerBackground(Level(s.now).sky[1].gradient, for: .tabView).tag(1)
            days(s).containerBackground(Level(s.now).sky[1].gradient, for: .tabView).tag(2)
        }
        .tabViewStyle(.verticalPage)
    }

    func first(_ s: Snapshot, _ several: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if several {
                Button { places.next() } label: {
                    HStack(spacing: 4) { Text(s.place.name).font(.headline); Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).opacity(0.75) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(s.place.name), skift sted")
            } else {
                Text(s.place.name).font(.headline)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(kr(s.now)).font(.system(size: 44, weight: .light))
                Text("kr/kWh").font(.footnote).opacity(0.8)
            }
            Label("\(Level(s.now).word) lige nu", systemImage: Level(s.now).symbol).labelStyle(Tight()).font(.footnote.weight(.medium))
            Spacer(minLength: 4)
            if let b = s.best {
                VStack(alignment: .leading, spacing: 0) {
                    Text((s.place.hasCar ? "Bedst at lade" : "Billigst") + (s.place.deadline(at: s.date).map { " før \(dayName($0, from: s.date)) kl. \(two(dk.component(.hour, from: $0)))" } ?? "")).font(.caption2).opacity(0.75)
                    Text("\(day(b.start, s.date)) kl. \(b.span)").font(.headline)
                    Text("\(b.known ? "" : "ca. ")" + (s.place.hasCar ? "\(whole(b.price * s.place.kwh)) kr, " : "") + "\(kr(b.price)) kr/kWh").font(.caption2).opacity(0.85)
                }
                .padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12)).accessibilityElement(children: .combine)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "I dag", "I morgen" eller "Fre. 8/1". Datoen er med, så næste fredag ikke bliver forvekslet med i dag
    func day(_ d: Date, _ now: Date) -> String {
        let n = dayName(d, from: now).capFirst
        return n.hasSuffix(".") ? "\(n) \(dk.component(.day, from: d))/\(dk.component(.month, from: d))" : n
    }

    func days(_ s: Snapshot) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Bedst hver dag").font(.headline)
                ForEach(s.daily, id: \.start) { w in
                    HStack {
                        Text(dayName(w.ready, from: s.date, short: true).capFirst).fontWeight(.semibold).frame(width: 46, alignment: .leading)
                        Text(w.span)
                        Spacer(minLength: 2)
                        Text(kr(w.price)).foregroundStyle(barColor(w.price)).opacity(w.known ? 1 : 0.85)
                    }
                    .font(.footnote).padding(.vertical, 3).accessibilityElement(children: .combine)
                }
                Text("Kl. og kr/kWh. Dagen er den, bilen er klar til.").font(.caption2).opacity(0.7)
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.trailing, 10)  // plads til rullebjælken
        }
        .foregroundStyle(.white)
    }
}

/// Det næste døgn som den samme lysende kurve som på telefonen
struct UrKurve: View {
    let s: Snapshot
    var body: some View {
        let h = Array(s.hours.prefix(24)), top = h.max { $0.price < $1.price }!, low = h.min { $0.price < $1.price }!
        VStack(alignment: .leading, spacing: 4) {
            Text("Næste døgn").font(.headline)
            Text("L: \(kr(low.price)) kl. \(two(low.hour))  H: \(kr(top.price)) kl. \(two(top.hour))").font(.caption2).opacity(0.85)
            Canvas { c, size in
                let bottom = size.height - 16, step = size.width / CGFloat(h.count)
                let high = max(1, top.price * 1.1), floor = min(0, low.price)
                let y = { (p: Double) in bottom - CGFloat((p - floor) / (high - floor)) * (bottom - 6) }
                // Lyst felt bag det bedste tidspunkt, hvis det ligger i det næste døgn
                if let b = s.best {
                    let r = h.indices.filter { h[$0].start >= b.start && h[$0].start < b.end }
                    if let a = r.first { c.fill(Path(roundedRect: CGRect(x: CGFloat(a) * step, y: 0, width: CGFloat(r.count) * step, height: bottom), cornerRadius: 4), with: .color(.white.opacity(0.18))) }
                }
                c.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(0))); $0.addLine(to: CGPoint(x: size.width, y: y(0))) }, with: .color(.white.opacity(0.3)))
                for (i, t) in h.enumerated() where t.hour % 6 == 0 {
                    c.draw(Text(two(t.hour)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)), at: CGPoint(x: min(size.width - 8, max(8, CGFloat(i) * step)), y: bottom + 9))
                }
                let path = curve(h.enumerated().map { CGPoint(x: (CGFloat($0) + 0.5) * step, y: y($1.price)) })
                let paint = GraphicsContext.Shading.linearGradient(Gradient(stops: [3.6, 2.6, 1.4, 0.5].map { .init(color: barColor($0), location: (3.6 - $0) / 3.1) }),
                                                                   startPoint: CGPoint(x: 0, y: y(3.6)), endPoint: CGPoint(x: 0, y: y(0.5)))
                c.drawLayer { g in g.addFilter(.blur(radius: 4)); g.stroke(path, with: paint, lineWidth: 5) }
                c.stroke(path, with: paint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            .accessibilityHidden(true)
        }
        .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
    }
}
