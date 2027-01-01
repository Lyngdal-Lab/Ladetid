// Varsler på telefonen: godt ladetidspunkt og høj elpris. Telefonen laver dem selv ud fra prognosen, så der er ingen server og ingen konto.
// Hver gang prognosen er hentet, bliver de planlagte varsler slettet og lavet forfra, så de følger med, når prognosen flytter sig.
import BackgroundTasks
import SwiftUI
import UserNotifications

/// Uden denne viser iPhone ikke varslet, hvis appen er åben, når det kommer
final class AlertsWhileOpen: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertsWhileOpen()
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
}

enum Alerts {
    static let task = "dk.lyngdallab.ladetid.varsler"  // skal passe med BGTaskSchedulerPermittedIdentifiers i project.yml
    static let goodKey = "varsel-lad", highKey = "varsel-dyr", limitKey = "varsel-graense", placeKey = "varsel-sted"
    private static let sentKey = "varsel-planlagt"  // id: tidspunkt, så det samme varsel ikke kommer to gange
    private static var box: UserDefaults { .standard }
    static var on: Bool { box.bool(forKey: goodKey) || box.bool(forKey: highKey) }

    /// Det sted, varslerne gælder. Er det slettet, bruges det første
    static func place(_ list: [Place]) -> Place? { list.first { $0.id.uuidString == box.string(forKey: placeKey) } ?? list.first }

    static func upcoming(_ f: Forecast, _ list: [Place], now: Date = .now) -> [Notice] {
        guard let p = place(list) else { return [] }
        return notices(f, place: p, good: box.bool(forKey: goodKey), high: box.bool(forKey: highKey), limit: box.object(forKey: limitKey) as? Double ?? 3, now: now)
    }

    /// Planlægger alle varsler forfra. background: appen er ikke åben, så et varsel, der skulle være kommet for lidt siden, sendes med det samme
    @MainActor static func update(_ f: Forecast, _ list: [Place], background: Bool = false) {
        let center = UNUserNotificationCenter.current(), now = Date.now
        center.removeAllPendingNotificationRequests()
        guard on else { return }
        var sent = (box.dictionary(forKey: sentKey) as? [String: Double] ?? [:]).filter { $0.value > now.timeIntervalSince1970 - 8 * 86400 }
        let already = Set(sent.filter { $0.value <= now.timeIntervalSince1970 }.keys)
        sent = sent.filter { already.contains($0.key) }
        var test = false
        #if DEBUG
        test = Demo.has("-varsel-nu")  // prøven skal kunne se et rigtigt varsel efter 45 sekunder
        #endif
        for (i, n) in upcoming(f, list, now: now).enumerated() where test || !already.contains(n.id) {
            var wait = n.fire.timeIntervalSince(now)
            if wait <= 0 { wait = background && (8..<22).contains(dk.component(.hour, from: now)) ? 5 : 0 }
            if test, i == 0 { wait = 45 }
            sent[n.id] = now.timeIntervalSince1970 + wait
            guard wait > 0 else { continue }  // appen er åben, og rådet står på forsiden
            let c = UNMutableNotificationContent()
            c.title = n.title; c.body = n.body; c.sound = .default
            if list.count > 1, let p = place(list) { c.subtitle = p.name }
            center.add(UNNotificationRequest(identifier: n.id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, wait), repeats: false)))
        }
        box.set(sent, forKey: sentKey)
        askForRefresh(now)
    }

    /// Beder om at hente nye priser i baggrunden efter de to daglige prognoser og før kl. 20. iOS bestemmer selv, om og hvornår det sker
    private static func askForRefresh(_ now: Date) {
        let times = [(7, 30), (14, 45), (18, 30)].compactMap { dk.nextDate(after: now, matching: DateComponents(hour: $0.0, minute: $0.1), matchingPolicy: .nextTime) }
        let r = BGAppRefreshTaskRequest(identifier: task)
        r.earliestBeginDate = times.min()
        try? BGTaskScheduler.shared.submit(r)
    }

    /// Kaldes af iOS, når appen må hente nyt i baggrunden
    @MainActor static func refresh() async {
        guard on else { return }
        askForRefresh(.now)  // bed om den næste først, så kæden ikke knækker, hvis nettet er væk
        if let f = await Store.load(), let list = SavedPlaces.load()?.list { update(f, list, background: true) }
    }

    static func allow() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }
}

/// Siden med de to kontakter. Åbnes med klokken nederst på forsiden
struct AlertsPage: View {
    let places: [Place], forecast: Forecast?
    @AppStorage(Alerts.goodKey) var good = false
    @AppStorage(Alerts.highKey) var high = false
    @AppStorage(Alerts.limitKey) var limit = 3.0
    @AppStorage(Alerts.placeKey) var chosen = ""
    @State var denied = false
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL

    var body: some View {
        let car = Alerts.place(places)?.hasCar ?? true
        NavigationStack {
            Form {
                Section {
                    Toggle(car ? "Godt ladetidspunkt" : "Billig strøm", isOn: ask($good)).accessibilityIdentifier("varsel-lad")
                } footer: {
                    Text("Når det billigste tidspunkt nærmer sig. Det samme, som står øverst på forsiden, også når du har valgt en frist.")
                }
                Section {
                    Toggle("Høj elpris", isOn: ask($high)).accessibilityIdentifier("varsel-dyr")
                    if high {
                        Picker("Når prisen er over", selection: $limit) {
                            ForEach([2, 2.5, 3, 4, 5], id: \.self) { Text("\(kr($0)) kr/kWh").tag($0) }
                        }
                    }
                } footer: {
                    Text("Højst én gang i døgnet, før de dyreste timer.")
                }
                if denied {
                    Section {
                        Text("Ladetid må ikke sende meddelelser. Slå det til i telefonens indstillinger.")
                        Button("Åbn Indstillinger") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } }
                    }
                }
                if good || high {
                    if places.count > 1 {
                        Picker("Sted", selection: $chosen) {
                            if !places.contains(where: { $0.id.uuidString == chosen }) { Text(places[0].name).tag(chosen) }
                            ForEach(places) { Text($0.name).tag($0.id.uuidString) }
                        }
                    }
                    Section {
                        let next = (forecast.map { Alerts.upcoming($0, places) } ?? []).filter { $0.fire > .now }
                        if next.isEmpty { Text("Ingen lige nu").foregroundStyle(.secondary) }
                        ForEach(next.prefix(3)) { n in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(dayNameLong(n.fire, from: .now).capFirst) kl. \(two(dk.component(.hour, from: n.fire)))").font(.footnote).foregroundStyle(.secondary)
                                Text("\u{201D}\(n.title)\u{201D}")  // ordret, som det kommer til at stå på telefonen
                            }
                            .accessibilityElement(children: .combine).accessibilityIdentifier("naeste-varsel")
                        }
                    } header: { Text("Næste varsler") } footer: {
                        Text("Varslet kommer en time før. Er det om natten, får du det kl. 20 aftenen før. Tidspunkterne kan flytte sig med prognosen. Telefonen henter selv nye priser, når den har lejlighed til det, så åbn appen en gang imellem.")
                    }
                }
            }
            .navigationTitle("Varsler").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Færdig") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .onChange(of: [good, high]) { plan() }
        .onChange(of: limit) { plan() }
        .onChange(of: chosen) { plan() }
        // Er tilladelsen taget væk i telefonens indstillinger, skal siden sige det
        .task { if good || high { denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied } }
    }

    func plan() { if let forecast { Alerts.update(forecast, places) } }

    /// Kontakten spørger om lov til meddelelser, første gang den bliver slået til. Siger man nej, går den tilbage
    func ask(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue }, set: { new in
            value.wrappedValue = new
            guard new else { return }
            Task { @MainActor in
                denied = !(await Alerts.allow())
                if denied { value.wrappedValue = false } else { plan() }
            }
        })
    }
}
