// Selve widgetten: indstillinger, hentning af data og de fire størrelser.
import AppIntents
import SwiftUI
import WidgetKit

// ---------- Indstillinger (hold fingeren på widgetten, og vælg "Rediger widget") ----------

/// Et af de steder, brugeren har oprettet i appen
struct PlaceEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Sted"
    static var defaultQuery = PlaceQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PlaceQuery: EntityQuery {
    var all: [PlaceEntity] { (SavedPlaces.load()?.list ?? []).map { PlaceEntity(id: $0.id.uuidString, name: $0.name) } }
    func entities(for ids: [String]) async throws -> [PlaceEntity] { all.filter { ids.contains($0.id) } }
    func suggestedEntities() async throws -> [PlaceEntity] { all }
}

struct PlaceIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Vælg sted"
    static var description = IntentDescription("Vælg et af de steder, du har oprettet i appen. Vælger du ikke noget, vises det første. Du kan også skifte ved at trykke på navnet i widgetten.")
    @Parameter(title: "Sted") var chosen: PlaceEntity?

    /// Det valgte sted med de nyeste indstillinger fra appen. Er intet valgt, eller er stedet slettet, bruges det første.
    /// nil = appen er ikke sat op endnu, og så må der ikke vises en pris, der måske er forkert
    var place: Place? {
        guard let s = SavedPlaces.load(), s.welcomed else { return nil }
        // Har man trykket på navnet i widgetten, gælder det sted
        let tapped = UserDefaults.standard.string(forKey: SetPlace.key(slot))
        return s.list.first { $0.id.uuidString == tapped } ?? s.list.first { $0.id.uuidString == chosen?.id } ?? s.list.first
    }
    /// Widgets med hver sit valgte sted skifter hver for sig. Widgets med samme valg følges ad
    var slot: String { chosen?.id ?? "" }
    /// Trykket på navnet: gå til det næste sted på listen. nil = der er kun ét sted
    var next: SetPlace? {
        guard let list = SavedPlaces.load()?.list, list.count > 1, let i = list.firstIndex(where: { $0.id == place?.id }) else { return nil }
        return SetPlace(slot: slot, to: list[(i + 1) % list.count].id.uuidString)
    }
}

/// Trykket på stedets navn. Valget huskes, og iOS tegner widgetten igen.
struct SetPlace: AppIntent {
    static var title: LocalizedStringResource = "Skift sted"
    static var isDiscoverable = false
    static func key(_ slot: String) -> String { "sted-" + slot }
    @Parameter(title: "Widget") var slot: String
    @Parameter(title: "Sted") var to: String
    init() {}
    init(slot: String, to: String) { self.slot = slot; self.to = to }
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(to, forKey: Self.key(slot))
        return .result()
    }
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
    var next: SetPlace? = nil  // skifter til det næste sted
    var setUp = true  // false = åbn appen, og vælg et sted
}

struct Provider: AppIntentTimelineProvider {
    var mode: Mode { Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .hours }

    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: Snapshot(Store.example, place: Place(), at: .now), mode: .hours) }

    func snapshot(for c: PlaceIntent, in context: Context) async -> Entry {
        if context.isPreview { return placeholder(in: context) }
        guard let place = c.place else { return Entry(date: .now, snapshot: nil, mode: .hours, setUp: false) }
        return Entry(date: .now, snapshot: (await Store.load()).flatMap { Snapshot($0, place: place, at: .now) }, mode: mode, next: c.next)
    }

    /// Ét billede pr. time de næste 12 timer, så "Nu" altid passer. Nye data hentes ca. hver anden time.
    func timeline(for c: PlaceIntent, in context: Context) async -> Timeline<Entry> {
        // Appen beder selv om en ny tegning, når der bliver oprettet et sted
        guard let place = c.place else { return Timeline(entries: [Entry(date: .now, snapshot: nil, mode: .hours, setUp: false)], policy: .never) }
        guard let f = await Store.load() else {
            return Timeline(entries: [Entry(date: .now, snapshot: nil, mode: .hours)], policy: .after(.now.addingTimeInterval(900)))
        }
        let next = dk.dateInterval(of: .hour, for: .now)!.end
        let times = [Date.now] + (0..<12).map { next.addingTimeInterval(Double($0) * 3600) }
        let switchTo = c.next
        return Timeline(entries: times.map { Entry(date: $0, snapshot: Snapshot(f, place: place, at: $0), mode: mode, next: switchTo) },
                        policy: .after(.now.addingTimeInterval(7200)))
    }
}

// ---------- Visning ----------

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    let e: Entry
    var placeButton: PlaceButton? { e.next.map { next in { label in AnyView(Button(intent: next) { label }.buttonStyle(.plain)) } } }

    var body: some View {
        Group {
            if let s = e.snapshot {
                switch family {
                case .systemMedium:
                    MediumCard(s: s, mode: e.mode, place: placeButton) { m, label in AnyView(Button(intent: SetMode(m)) { label }.buttonStyle(.plain)) }
                case .systemSmall:
                    SmallCard(s: s, place: placeButton)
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
                Text(e.setUp ? "Henter priser …" : "Åbn Ladetid, og vælg dit sted").multilineTextAlignment(.center).foregroundStyle(.white)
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
