// Selve widgetten: indstillinger, hentning af data og de fire størrelser.
import AppIntents
import SwiftUI
import WidgetKit

// ---------- Indstillinger (hold fingeren på widgetten, og vælg "Rediger widget") ----------

/// Et netselskab i listen. Navnene kommer fra data.json.
struct GridEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Netselskab"
    static var defaultQuery = GridQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct GridQuery: EntityStringQuery {
    func all() async -> [GridEntity] {
        (await Store.load())?.grids.map { GridEntity(id: $0.key, name: $0.value.name) }.sorted { $0.name < $1.name } ?? []
    }
    func entities(for ids: [String]) async throws -> [GridEntity] { await all().filter { ids.contains($0.id) } }
    func entities(matching s: String) async throws -> [GridEntity] { await all().filter { $0.name.localizedCaseInsensitiveContains(s) } }
    func suggestedEntities() async throws -> [GridEntity] { await all() }
    func defaultResult() async -> GridEntity? { GridEntity(id: Place().grid, name: "Dinel") }
}

struct PlaceIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Vælg sted"
    static var description = IntentDescription("Prisen afhænger af, hvor du bor.")
    @Parameter(title: "Navn", default: "Hjemme") var name: String
    @Parameter(title: "Netselskab") var grid: GridEntity?
    @Parameter(title: "Timer at lade", default: 4, inclusiveRange: (1, 12)) var hours: Int
    @Parameter(title: "Tillæg i øre/kWh", default: 0) var supplement: Double

    var place: Place { Place(name: name, grid: grid?.id ?? Place().grid, hours: hours, supplement: supplement) }
}

/// Trykket på "Timer" eller "Dage". Valget huskes, og iOS tegner widgetten igen.
struct SetMode: AppIntent {
    static var title: LocalizedStringResource = "Skift visning"
    static var isDiscoverable = false
    @Parameter(title: "Visning") var mode: String
    init() {}
    init(_ m: Mode) { mode = m.rawValue }
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(mode, forKey: "mode")
        return .result()
    }
}

// ---------- Data ----------

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    let mode: Mode
}

struct Provider: AppIntentTimelineProvider {
    var mode: Mode { Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .hours }

    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: Snapshot(Store.example, place: Place(), at: .now), mode: .hours) }

    func snapshot(for c: PlaceIntent, in context: Context) async -> Entry {
        if context.isPreview { return placeholder(in: context) }
        return Entry(date: .now, snapshot: (await Store.load()).flatMap { Snapshot($0, place: c.place, at: .now) }, mode: mode)
    }

    /// Ét billede pr. time de næste 12 timer, så "Nu" altid passer. Nye data hentes ca. hver anden time.
    func timeline(for c: PlaceIntent, in context: Context) async -> Timeline<Entry> {
        guard let f = await Store.load() else {
            return Timeline(entries: [Entry(date: .now, snapshot: nil, mode: .hours)], policy: .after(.now.addingTimeInterval(900)))
        }
        let next = dk.dateInterval(of: .hour, for: .now)!.end
        let times = [Date.now] + (0..<12).map { next.addingTimeInterval(Double($0) * 3600) }
        return Timeline(entries: times.map { Entry(date: $0, snapshot: Snapshot(f, place: c.place, at: $0), mode: mode) },
                        policy: .after(.now.addingTimeInterval(7200)))
    }
}

// ---------- Visning ----------

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    let e: Entry

    var body: some View {
        Group {
            if let s = e.snapshot {
                switch family {
                case .systemMedium:
                    MediumCard(s: s, mode: e.mode) { m, label in AnyView(Button(intent: SetMode(m)) { label }.buttonStyle(.plain)) }
                case .systemSmall:
                    SmallCard(s: s)
                case .accessoryInline:
                    Label("\(kr(s.now)) kr · lad \(s.best.map { "\(dayName($0.start, from: s.date)) \($0.span)" } ?? "–")", systemImage: "powerplug.fill")
                default:  // låseskærmen
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(kr(s.now)) kr/kWh").font(.headline)
                        if let b = s.best { Text("Lad \(dayName(b.start, from: s.date))\nkl. \(b.span)") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Henter priser …").foregroundStyle(.white)
            }
        }
        .containerBackground(for: .widget) { Sky(price: e.snapshot?.now ?? 1.5) }
    }
}

struct LadetidWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Ladetid", intent: PlaceIntent.self, provider: Provider()) { WidgetView(e: $0) }
            .configurationDisplayName("Elpris og ladetid")
            .description("Prisen nu, de næste timer eller dage, og hvornår du skal lade.")
            .supportedFamilies([.systemMedium, .systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

#if DEBUG
/// Kontrol til fejlsøgning: den simplest mulige widget uden indstillinger, net og knapper. Kommer ikke med i den færdige app.
struct PlainWidget: Widget {
    struct E: TimelineEntry { let date: Date }
    struct P: TimelineProvider {
        func placeholder(in context: Context) -> E { E(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (E) -> Void) { completion(E(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<E>) -> Void) { completion(Timeline(entries: [E(date: .now)], policy: .never)) }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Kontrol", provider: P()) { _ in Text("Kontrol").containerBackground(.blue, for: .widget) }
            .configurationDisplayName("Kontrol")
            .supportedFamilies([.systemSmall])
    }
}
#endif

@main
struct LadetidWidgets: WidgetBundle {
    var body: some Widget {
        LadetidWidget()
        #if DEBUG
        PlainWidget()
        #endif
    }
}
