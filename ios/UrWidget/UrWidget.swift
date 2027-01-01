// Ladetid på urskiven: prisen nu og det bedste tidspunkt at lade. Viser det sted, der er valgt i appen på uret.
import SwiftUI
import WidgetKit

struct UrEntry: TimelineEntry { let date: Date; let snapshot: Snapshot? }

struct UrProvider: TimelineProvider {
    var place: Place? {
        guard let s = SavedPlaces.load() else { return nil }
        return s.list.first { $0.id == s.current } ?? s.list.first
    }
    func placeholder(in context: Context) -> UrEntry { UrEntry(date: .now, snapshot: Snapshot(Store.example, place: Place(), at: .now)) }
    func getSnapshot(in context: Context, completion: @escaping (UrEntry) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        Task { completion(UrEntry(date: .now, snapshot: (await Store.load()).flatMap { f in place.flatMap { Snapshot(f, place: $0, at: .now) } })) }
    }
    /// Ét billede pr. time de næste 12 timer. Nye priser hentes cirka hver tredje time, for uret har mindre batteri at give af
    func getTimeline(in context: Context, completion: @escaping (Timeline<UrEntry>) -> Void) {
        guard let place else { return completion(Timeline(entries: [UrEntry(date: .now, snapshot: nil)], policy: .never)) }  // appen beder selv om en ny
        Task {
            guard let f = await Store.load() else { return completion(Timeline(entries: [UrEntry(date: .now, snapshot: nil)], policy: .after(.now.addingTimeInterval(1800)))) }
            let next = dk.dateInterval(of: .hour, for: .now)!.end
            let times = [Date.now] + (0..<12).map { next.addingTimeInterval(Double($0) * 3600) }
            completion(Timeline(entries: times.map { UrEntry(date: $0, snapshot: Snapshot(f, place: place, at: $0)) }, policy: .after(.now.addingTimeInterval(10800))))
        }
    }
}

struct UrWidgetView: View {
    @Environment(\.widgetFamily) var family
    let e: UrEntry
    var body: some View {
        Group {
            if let s = e.snapshot {
                let when = s.best.map { "\(dayName($0.start, from: s.date)) \($0.span)" } ?? "–"
                switch family {
                case .accessoryInline: Text("\(kr(s.now)) kr · lad \(when)")
                case .accessoryCircular: VStack(spacing: -1) { Image(systemName: Level(s.now).symbol).font(.caption2); Text(kr(s.now)).font(.system(size: 17, weight: .semibold)).minimumScaleFactor(0.6) }
                case .accessoryCorner: Text(kr(s.now)).font(.system(size: 20, weight: .semibold)).minimumScaleFactor(0.6).widgetCurvesContent().widgetLabel("Lad \(when)")
                default:
                    VStack(alignment: .leading, spacing: 0) {
                        Label("\(kr(s.now)) kr/kWh", systemImage: Level(s.now).symbol).labelStyle(Tight()).font(.headline).widgetAccentable()
                        if let b = s.best { Text("\(s.place.hasCar ? "Lad" : "Billigst") \(dayName(b.start, from: s.date))\nkl. \(b.span)") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Image(systemName: "bolt.fill")
            }
        }
        .monospacedDigit().containerBackground(.clear, for: .widget)
    }
}

@main
struct UrWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LadetidUr", provider: UrProvider()) { UrWidgetView(e: $0) }
            .configurationDisplayName("Elpris og ladetid")
            .description("Prisen nu, og hvornår du skal lade.")
            .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .accessoryCorner])
    }
}
