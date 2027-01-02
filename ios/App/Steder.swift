// Brugerens steder: gemte valg, velkomst, listen over steder, indstillinger for et sted og opslag af netselskab.
import SwiftUI
import MapKit
import WidgetKit

/// Stederne og deres indstillinger. Gemmes kun på telefonen
final class Places: ObservableObject {
    @Published var list: [Place] {
        didSet {
            save()
            if list != oldValue { WidgetCenter.shared.reloadAllTimelines() }  // widgetten skal vise de nye valg med det samme
        }
    }
    @Published var current: UUID { didSet { save() } }
    @Published var welcomed: Bool { didSet { save() } }
    /// Det sted, der vises nu
    var shown: Place { list.first { $0.id == current } ?? list[0] }

    init() {
        var s = SavedPlaces(list: [Place()], current: UUID(), welcomed: false)
        if Demo.has("-demo") {  // to steder til skærmbilleder
            s = SavedPlaces(list: [Place(), Place(name: "Sommerhus", grid: "5790000705184")], current: UUID(), welcomed: true)
        } else if Demo.has("-to-steder") {  // to steder, som bliver gemt. Bruges af prøverne
            s = SavedPlaces(list: [Place(), Place(name: "Sommerhus", grid: "5790000705184")], current: UUID(), welcomed: true)
        } else if Demo.has("-ny") {  // som første gang, appen åbnes. Bruges af prøverne
        } else if let x = SavedPlaces.load() {
            s = x
        }
        if Demo.has("-batteri") { s.list[0].battery = 75; s.list[0].fitBattery(old: nil) }  // til prøver og billeder
        list = s.list; welcomed = s.welcomed
        current = s.list.contains { $0.id == s.current } ? s.current : s.list[0].id
        // Flyt stederne fra den første testudgave over i det fælles rum, så widgetten også kan se dem
        if welcomed, !Demo.has("-demo") { save(); WidgetCenter.shared.reloadAllTimelines() }
    }
    private func save() {
        let s = SavedPlaces(list: list, current: current, welcomed: welcomed)
        s.save(); WatchLink.shared.send(s)
    }
    /// Gemmer et nyt eller ændret sted
    func keep(_ p: Place) {
        if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p) }
        current = p.id
    }
    /// Der skal altid være mindst ét sted
    func remove(_ id: UUID) {
        guard list.count > 1 else { return }
        if current == id { current = list.first { $0.id != id }!.id }
        list.removeAll { $0.id == id }
    }
}

/// Første gang appen åbnes: find netselskabet, så prisen passer fra starten
struct Welcome: View {
    @ObservedObject var places: Places
    let forecast: Forecast?
    @State var place = Place(grid: "")

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "bolt.circle.fill").font(.system(size: 60)).foregroundStyle(.green)
                        Text("Lad, når strømmen er billig").font(.title.bold()).fixedSize(horizontal: false, vertical: true)
                        Text("Se strømprisen time for time og en uge frem, og find det billigste tidspunkt at lade bilen eller sætte vasken over.")
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
                GridFinder(forecast: forecast, grid: $place.grid)
                Section { CarPicker(kw: $place.kw) } footer: { CarPicker.help(place) }
                if place.hasCar { BatteryField(place: $place) }
            }
            .safeAreaInset(edge: .bottom) {
                let ready = forecast?.grids[place.grid] != nil
                VStack(spacing: 8) {
                    if !ready {
                        Text(forecast == nil ? "Henter priserne …" : "Find dit netselskab først").font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("mangler")
                    }
                    Button { place.fitBattery(old: nil); places.list = [place]; places.current = place.id; places.welcomed = true } label: {
                        Text("Kom i gang").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(ready ? AnyShapeStyle(.black) : AnyShapeStyle(.secondary))  // sort på grøn er lettest at læse
                    }
                    .buttonStyle(.borderedProminent).tint(.green)
                    .disabled(!ready)
                }
                .frame(maxWidth: 520).frame(maxWidth: .infinity)  // ikke en kæmpe knap på iPad
                .padding(16).background(.bar)
            }
        }
    }
}

/// Listen over steder med prisen lige nu
struct PlacesList: View {
    @ObservedObject var places: Places
    let forecast: Forecast?, now: Date
    @Environment(\.dismiss) var dismiss
    @State var edited: Place?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(places.list) { p in
                        HStack {
                            Button { places.current = p.id; dismiss() } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).font(.headline)
                                        Text(forecast?.grids[p.grid]?.name ?? "").font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let s = forecast.flatMap({ Snapshot($0, place: p, at: now) }) {
                                        Image(systemName: Level(s.now).symbol).foregroundStyle(Level(s.now).color)
                                        Text(kr(s.now)).font(.title2.weight(.light)).monospacedDigit()
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button { edited = p } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }
                                .buttonStyle(.borderless).accessibilityLabel("Indstillinger for \(p.name)")
                        }
                    }
                    .onDelete { i in i.map { places.list[$0].id }.forEach(places.remove) }
                    .onMove { places.list.move(fromOffsets: $0, toOffset: $1) }
                    .deleteDisabled(places.list.count < 2)
                } footer: {
                    Text("Prisen er i kr/kWh lige nu. Stryg til venstre på et sted for at slette det.")
                }
                Button { edited = Place(name: "", grid: "") } label: { Label("Tilføj sted", systemImage: "plus") }
            }
            .navigationTitle("Steder")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Færdig") { dismiss() } } }
            .sheet(item: $edited) { p in PlaceForm(places: places, forecast: forecast, place: p) }
        }
        .preferredColorScheme(.dark)
    }
}

/// Indstillinger for ét sted. Intet gemmes, før man trykker Gem
struct PlaceForm: View {
    @ObservedObject var places: Places
    let forecast: Forecast?
    @State var place: Place
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let isNew = !places.list.contains { $0.id == place.id }
        NavigationStack {
            Form {
                Section("Navn") {
                    TextField("Fx Hjemme eller Sommerhus", text: $place.name).accessibilityIdentifier("navn")
                }
                GridFinder(forecast: forecast, grid: $place.grid)
                Section { CarPicker(kw: $place.kw) } footer: { CarPicker.help(place) }
                if place.hasCar { BatteryField(place: $place) }
                Section {
                    HStack {
                        Text("Tillæg")
                        TextField("0", value: $place.supplement, format: .number.locale(Locale(identifier: "da_DK")))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        Text("øre/kWh").foregroundStyle(.secondary)
                    }
                } header: { Text("Elselskabets tillæg") } footer: {
                    Text("Det, dit elselskab lægger oven i elprisen. Det står på elregningen eller i din aftale. Skriv det med moms, eller lad feltet stå på 0. Nettariffen (lav, høj og spids) er allerede regnet med.")
                }
                if !isNew, places.list.count > 1 {
                    Button("Slet stedet", role: .destructive) { places.remove(place.id); dismiss() }
                }
            }
            .navigationTitle(isNew ? "Nyt sted" : place.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuller") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gem") {
                        place.name = place.name.trimmingCharacters(in: .whitespaces)
                        place.supplement = min(200, max(0, place.supplement))
                        place.fitBattery(old: places.list.first { $0.id == place.id })
                        places.keep(place); dismiss()
                    }
                    .disabled(place.name.trimmingCharacters(in: .whitespaces).isEmpty || forecast?.grids[place.grid] == nil)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Bilens batteri: find bilen i listen, eller skriv tallet selv. Valgfrit: uden det ser forsiden ud, som den altid har gjort
struct BatteryField: View {
    @Binding var place: Place
    @State var text = ""
    @State var searching = false
    private func parse(_ t: String) -> Double? { Double(t.replacingOccurrences(of: ",", with: ".")) }
    private func show(_ v: Double?) -> String { v.map { $0.formatted(.number.grouping(.never).locale(Locale(identifier: "da_DK"))) } ?? "" }

    var body: some View {
        Section {
            Button { searching = true } label: {
                HStack {
                    Label(place.car ?? "Find din bil", systemImage: place.car == nil ? "magnifyingglass" : "car.fill").multilineTextAlignment(.leading)
                    Spacer()
                    if place.car != nil { Text("Skift").foregroundStyle(.secondary) }
                }
                .contentShape(Rectangle())
            }
            .tint(.primary).accessibilityIdentifier("find-bil")
            .sheet(isPresented: $searching) { CarSearch { c in place.battery = c.kwh; place.car = c.name } }
            HStack {
                Text("Batteri")
                TextField("Valgfrit", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityIdentifier("batteri")
                Text("kWh").foregroundStyle(.secondary)
            }
            .onAppear { text = show(place.battery) }
            .onChange(of: text) { _, t in
                // Har man selv skrevet et andet tal, passer bilens navn ikke længere
                if parse(t) != place.battery { place.battery = parse(t); place.car = nil }
            }
            .onChange(of: place.battery) { _, b in if parse(text) != b { text = show(b) } }
        } footer: {
            if !text.isEmpty, !Place.batteryRange.contains(place.battery ?? 0) {
                Text("Skriv et tal mellem 10 og 200.").foregroundStyle(.orange)
            } else {
                Text("Så kan du vælge fra og til procent på forsiden. Tallet er det, man kan bruge af batteriet, og du kan altid rette det. Der er regnet med, at 10 % af strømmen går tabt under opladningen.")
            }
        }
    }
}

/// Ladeeffekten: de almindelige valg, eller et tal, man selv skriver, fx 5,2 kW
struct CarPicker: View {
    @Binding var kw: Double
    @State private var own = false
    @State private var text = ""
    /// (kW, ampere). Effekten er 230 V gange ampere gange antal faser
    static let one: [(kw: Double, amp: Int)] = [(2.3, 10), (3.7, 16), (7.4, 32)]
    static let three: [(kw: Double, amp: Int)] = [(4.1, 6), (5.5, 8), (6.9, 10), (11, 16), (22, 32)]
    static let limits = 1.0...50.0
    /// Forklaringen under valget. 11 kW er valgt på forhånd, men passer ikke til alle biler
    static func help(_ p: Place) -> some View {
        Text(p.hasCar ? "Så hurtigt lader din bil hjemme. Mange nyere elbiler lader med 11 kW, men nogle kan kun klare fx 7,4 eller 3,7. Er du i tvivl, så se, hvad bilen eller laderen viser, mens den lader." : "Uden elbil viser appen, hvornår strømmen er billigst.")
    }
    /// "5,2" eller "5.2". nil, hvis det ikke kan være en ladeeffekt
    static func parse(_ t: String) -> Double? {
        Double(t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).flatMap { limits.contains($0) ? $0 : nil }
    }
    func number(_ x: Double) -> String { x.formatted(.number.locale(Locale(identifier: "da_DK"))) }
    func options(_ list: [(kw: Double, amp: Int)]) -> some View { ForEach(list, id: \.kw) { Text("\(number($0.kw)) kW · \($0.amp) A").tag($0.kw) } }

    var body: some View {
        Picker("Ladeeffekt", selection: Binding(get: { own ? -1 : kw }, set: { new in
            own = new < 0
            if own { text = kw > 0 ? number(kw) : "" } else { kw = new }
        })) {
            Text("Ingen elbil").tag(0.0)
            Section("1 fase") { options(Self.one) }
            Section("3 faser") { options(Self.three) }
            Text("Skriv selv").tag(-1.0)
        }
        .accessibilityIdentifier("ladeeffekt")
        // Et tal, der ikke er på listen, er skrevet selv
        .onAppear { if kw > 0, !(Self.one + Self.three).contains(where: { $0.kw == kw }) { own = true; text = number(kw) } }
        if own {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Din effekt")
                    TextField("Fx 5,2", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityIdentifier("egeneffekt")
                        .onChange(of: text) { if let x = Self.parse(text) { kw = x } }
                    Text("kW").foregroundStyle(.secondary)
                }
                Text(text.isEmpty || Self.parse(text) != nil ? "Brug det tal, bilen eller laderen viser, mens den lader." : "Skriv et tal mellem 1 og 50.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// Forslag til adresser, mens man skriver. Apple klarer halve adresser, men giver op ved mange stavefejl.
/// Kommer der ingen forslag, prøver vi derfor igen med å for aa og med et kortere vejnavn (tries)
@MainActor final class AddressSearch: NSObject, ObservableObject, @preconcurrency MKLocalSearchCompleterDelegate {
    @Published var hits: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()
    private var next: [String] = []  // de udgaver af teksten, der ikke er prøvet endnu
    /// Danmark med Bornholm. Steder uden for bliver sorteret fra, når de slås op
    static let denmark = MKCoordinateRegion(center: .init(latitude: 56.1, longitude: 11.2), span: .init(latitudeDelta: 4.2, longitudeDelta: 8.5))

    override init() {
        super.init()
        completer.delegate = self; completer.resultTypes = .address; completer.region = Self.denmark
    }
    func type(_ text: String) {
        if text.trimmingCharacters(in: .whitespaces).count < 3 { stop() } else { next = Self.tries(text); completer.queryFragment = text }
    }
    func stop() { next = []; completer.cancel(); hits = [] }
    /// "raadhuspladsn 2 aarhus" -> "rådhuspladsn 2 aarhus", "rådhusplads 2 aarhus", "rådhusplad 2 aarhus" ...
    nonisolated static func tries(_ text: String) -> [String] {
        var words = text.split(separator: " ").map(String.init)
        guard words.count > 1, let road = words.first, road.count > 5 else { return [] }
        let danish = road.replacingOccurrences(of: "aa", with: "å", options: .caseInsensitive)
        return ([danish] + (1...4).map { String(danish.dropLast($0)) }).filter { $0 != road && $0.count > 3 }.map { words[0] = $0; return words.joined(separator: " ") }
    }
    /// Ingen forslag: prøv den næste udgave af teksten
    private func retry() {
        hits = []
        if !next.isEmpty { completer.queryFragment = next.removeFirst() }
    }
    func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        // Forslag, der tydeligt ligger i et naboland, skal ikke fylde
        let abroad = ["Sverige", "Tyskland", "Norge", "Sweden", "Germany", "Norway"]
        hits = Array(c.results.filter { r in !abroad.contains { r.subtitle.hasSuffix($0) } }.prefix(4))
        if hits.isEmpty { retry() } else { next = [] }
    }
    func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) { retry() }

    /// Vej, husnummer og postnummer for et forslag eller en fri tekst. nil = ikke fundet i Danmark
    static func resolve(_ hit: MKLocalSearchCompletion? = nil, text: String = "") async -> (street: String, zip: String, city: String)? {
        let q = hit.map { MKLocalSearch.Request(completion: $0) } ?? MKLocalSearch.Request()
        if hit == nil { q.naturalLanguageQuery = text }
        q.region = denmark; q.resultTypes = .address
        guard let found = try? await MKLocalSearch(request: q).start(),
              var p: CLPlacemark = found.mapItems.map(\.placemark).first(where: { $0.isoCountryCode == "DK" }) else { return nil }
        // Kun en vej eller en by: brug det nærmeste hus, for opslaget kræver et husnummer
        if p.subThoroughfare == nil || p.postalCode == nil, let l = p.location, let near = try? await CLGeocoder().reverseGeocodeLocation(l).first { p = near }
        guard let road = p.thoroughfare, let number = p.subThoroughfare, let zip = p.postalCode else { return nil }
        // "1-3" er ét hus med flere numre. Det første er nok
        return ("\(road) \(number.split(whereSeparator: { "-–, ".contains($0) }).first ?? "1")", zip, p.locality ?? "")
    }
}

/// Find netselskabet med en adresse, eller vælg det i listen
struct GridFinder: View {
    let forecast: Forecast?
    @Binding var grid: String
    @StateObject var search = AddressSearch()
    @State var address = ""
    @State var message = ""
    @State var busy = false
    @State var nearby: [String] = []  // mulige netselskaber, når opslaget er nede
    @State var chosen = ""  // det forslag, der er trykket på. Det skal ikke give nye forslag
    @FocusState var typing: Bool

    var body: some View {
        Section {
            HStack {
                TextField("Skriv din adresse", text: $address)
                    .textContentType(.fullStreetAddress).autocorrectionDisabled().submitLabel(.search)
                    .focused($typing).onSubmit { find() }.accessibilityIdentifier("adresse")
                    .onChange(of: address) { _, t in if typing, t != chosen { message = ""; nearby = []; search.type(t) } }
                if busy { ProgressView() } else { Button("Find") { find() }.buttonStyle(.borderless).disabled(address.isEmpty) }
            }
            ForEach(Array(search.hits.enumerated()), id: \.offset) { i, h in
                Button { find(h) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(h.title).foregroundStyle(.primary)
                        let town = h.subtitle.replacingOccurrences(of: #",? ?(Danmark|Denmark)$"#, with: "", options: .regularExpression)
                        if !town.isEmpty { Text(town).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("forslag-\(i)")
            }
            if !message.isEmpty { Text(message).accessibilityIdentifier("svar").font(.subheadline).foregroundStyle(.secondary) }
            // Opslaget er nede: de mulige netselskaber ud fra postnummeret
            ForEach(nearby, id: \.self) { id in
                Button {
                    grid = id; nearby = []
                    message = "Valgt: \(forecast?.grids[id].map { plainName($0.name) } ?? ""). Det står på din elregning, hvis du er i tvivl."
                } label: { Label(forecast?.grids[id].map { plainName($0.name) } ?? id, systemImage: "bolt.horizontal") }
                .accessibilityIdentifier("muligt")
            }
            Picker("Netselskab", selection: $grid) {
                if forecast?.grids[grid] == nil { Text("Vælg").tag(grid) }
                ForEach((forecast?.grids ?? [:]).sorted { $0.value.name < $1.value.name }, id: \.key) { Text($0.value.name).tag($0.key) }
            }
            .pickerStyle(.navigationLink)
        } header: { Text("Netselskab") } footer: {
            Text("Netselskabet ejer ledningerne og er ikke det samme som dit elselskab, fx Andel Energi, Norlys eller OK. Transporten af strøm koster forskelligt fra sted til sted. Apple finder adressen, og Green Power Denmark finder netselskabet. Adressen bliver ikke gemt i appen.")
        }
    }

    /// hit = et forslag, man har trykket på. Uden det bruges teksten i feltet
    func find(_ hit: MKLocalSearchCompletion? = nil) {
        let text = address
        typing = false  // tastaturet skal ikke dække for svaret
        search.stop(); busy = true; message = ""; nearby = []
        grid = ""  // en ny søgning. Lykkes den ikke, skal det gamle netselskab ikke blive stående
        if let hit { chosen = hit.title; address = hit.title }
        Task {
            message = await answer(hit, text); busy = false
        }
    }

    func answer(_ hit: MKLocalSearchCompletion?, _ text: String) async -> String {
        // En fuld adresse kan slås op med det samme, også hvis Apple ikke svarer
        if hit == nil, let a = splitAddress(text) {
            let r = await lookup(a)
            if r.found { return r.text }
            if r.down { return fallback(String(a.suffix(4))) }
        }
        guard let a = await AddressSearch.resolve(hit, text: text) else {
            return "Adressen blev ikke fundet. Prøv med vej og by, eller vælg netselskabet i listen."
        }
        let clean = a.street.replacingOccurrences(of: #"[.,/\\]"#, with: " ", options: .regularExpression)
        let r = await lookup(clean + " " + a.zip)
        if r.down { return fallback(a.zip) }
        return r.found ? r.text + " Fundet ud fra \(a.street), \(a.zip) \(a.city)." : r.text
    }

    /// Når opslaget er nede: vælg ud fra postnummeret, eller vis de få mulige
    func fallback(_ zip: String) -> String {
        let ids = nearbyGrids(zip).filter { forecast?.grids[$0] != nil }
        guard let first = ids.first, let g = forecast?.grids[first] else { return "Opslaget svarer ikke lige nu. Prøv igen, eller vælg netselskabet i listen." }
        if ids.count == 1 {
            grid = first
            return "Opslaget svarer ikke lige nu. Ud fra postnummer \(zip) er det \(plainName(g.name)), og det er valgt. Tjek det på din elregning."
        }
        nearby = ids
        return "Opslaget svarer ikke lige nu. I \(zip) er det som regel et af disse. Det rigtige står på din elregning."
    }

    /// Slår adressen op og vælger netselskabet. text er svaret til brugeren
    func lookup(_ a: String) async -> (found: Bool, text: String, down: Bool) {
        var u = URLRequest(url: URL(string: "https://api.elnet.greenpowerdenmark.dk/api/supplierlookup/")!.appending(path: a), timeoutInterval: 10)
        u.setValue("Ladetid iPhone", forHTTPHeaderField: "User-Agent")
        guard !Demo.has("-opslag-nede"), let (d, r) = try? await URLSession.shared.data(for: u), let code = (r as? HTTPURLResponse)?.statusCode, code == 200 || code == 404
        else { return (false, "", true) }  // se fallback()
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let name = j["name"] as? String, !name.isEmpty
        else { return (false, "Vi kunne ikke finde netselskabet for \(a). Vælg det i listen. Det står på din elregning.", false) }
        let number = (j["def"] as? String) ?? (j["def"] as? Int).map { String(format: "%03d", $0) } ?? ""
        // Kendes nummeret ikke, prøves navnet, fx "Tarm Elværk Net" -> "Tarm Elværk"
        let grids = forecast?.grids ?? [:]
        guard let id = GRID_AREAS[number] ?? grids.first(where: { name.lowercased().hasPrefix($0.value.name.lowercased()) })?.key, let g = grids[id]
        else { return (false, "Dit netselskab er \(name), men det er ikke i appens liste endnu.", false) }
        grid = id
        return (true, "Fundet: \(g.name), \(Place(grid: id).area == "DK1" ? "vest" : "øst") for Storebælt.", false)
    }
}

/// "Algade 1, 2. tv, 4500 Nykøbing" -> "Algade 1 4500". Samme regler som splitAddress() i docs/index.html
func splitAddress(_ s: String) -> String? {
    func match(_ pattern: String, _ t: String) -> [String?]? {
        guard let e = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = e.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } }
    }
    // Det sidste firecifrede tal er postnummeret
    guard let z = match(#"(?:^|[\s,])(\d{4})(?=[\s,]|$)(?!.*[\s,]\d{4}(?:[\s,]|$))"#, s), let whole = z[0], let zip = z[1], let at = s.range(of: whole, options: .backwards) else { return nil }
    let rest = at.lowerBound == s.startIndex ? String(s[at.upperBound...]) : String(s[..<at.lowerBound])
    guard let m = match(#"^(.*?[^\d\s].*?\s\d+)(?:\s?([a-zæøå])(?=[\s,]|$))?"#, rest.trimmingCharacters(in: .whitespaces)), let street = m[1] else { return nil }
    let clean = (street + (m[2] ?? "")).replacingOccurrences(of: #"[.,/\\]"#, with: " ", options: .regularExpression)
    return clean.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) + " " + zip
}

/// Opslaget svarer med netområdets nummer. Her bliver det til numrene i data.json. Samme liste som i docs/index.html
let GRID_AREAS = [
    "016": "5790002502699",  // N1
    "032": "5790000610877",  // Nord Energi
    "051": "5790001095277",  // Elinord
    "131": "5790001089030",  // N1
    "141": "5790001090166",  // Hammel
    "151": "5790000704842",  // Konstant
    "232": "5790000610099",  // Dinel
    "244": "5790000392261",  // TREFOR
    "245": "5790000683345",  // Konstant
    "331": "5790000681358",  // Netselskabet Elværk
    "341": "5790000681105",  // Grindsted
    "344": "5790000611003",  // N1
    "347": "5790000395620",  // NOE
    "348": "5790000681327",  // RAH
    "351": "5790001090111",  // L-Net
    "370": "5790001095451",  // Aal
    "381": "5790000610839",  // Hurup
    "531": "5790000836727",  // Ravdex
    "532": "5790001088217",  // Veksel
    "533": "5790000392551",  // FLOW
    "553": "5790000610976",  // Vores Elnet
    "740": "5790000705184",  // Cerius
    "790": "5790000705689",  // Radius
    "860": "5790001089375",  // Zeanet
    "911": "5790000706686",  // TREFOR Øst (Bornholm)
]
