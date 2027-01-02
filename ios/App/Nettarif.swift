// "Nettariffer i hele landet" under "Om prognosen": hvad det koster at få strømmen frem, for alle netselskaber, vinter og sommer.
// Tallene regnes ud i tariff_overview() i forecast.py og kommer med data.json, så de retter sig selv.
import SwiftUI

struct Tariffs: View {
    let overview: [String: Forecast.Overview], own: String  // own: numret på det valgte steds netselskab
    @State private var season: String
    init(overview: [String: Forecast.Overview], own: String, now: Date) {
        self.overview = overview; self.own = own
        let start = (4...9).contains(dk.component(.month, from: now)) ? "summer" : "winter"
        _season = State(initialValue: overview[start] != nil ? start : overview.keys.first ?? start)
    }

    var body: some View {
        let rows = overview[season]?.rows ?? []
        List {
            Section {
                Picker("Årstid", selection: $season) { Text("Vinter").tag("winter"); Text("Sommer").tag("summer") }
                    .pickerStyle(.segmented).listRowSeparator(.hidden)
                Text(season == "winter" ? "1. oktober til 31. marts, øre/kWh med moms" : "1. april til 30. september, øre/kWh med moms")
                    .font(.footnote).foregroundStyle(.secondary).listRowSeparator(.hidden)
                if let i = rows.firstIndex(where: { $0.g.contains(own) }) {
                    TariffRow(row: rows[i], note: "Dit netselskab, nr. \(i + 1) af \(rows.count)").accessibilityIdentifier("egen-tarif")
                }
            }
            Section {
                ForEach(rows, id: \.g) { r in TariffRow(row: r, note: nil, mine: r.g.contains(own)) }
            } header: {
                // Samme bredder som i rækkerne, så overskrifterne står over tallene
                HStack(spacing: 4) {
                    Text("Billigst øverst").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach([("Lav", "00–06"), ("Høj", "dag"), ("Spids", "17–21")], id: \.0) { h in
                        VStack(spacing: 0) { Text(h.0); Text(h.1).font(.caption2) }.frame(width: TariffRow.cell)
                    }
                }
                .textCase(nil)
            } footer: {
                Text("Nettariffen er det, det koster at få strømmen frem til dig. Høj gælder resten af døgnet, også sent om aftenen. Listen er sorteret efter gennemsnittet over døgnet. Man kan ikke selv vælge netselskab, for det følger adressen. Energinets tariffer og elafgiften er ens for alle og ikke med her.\n\nTallene hentes hver dag fra Energinet. Står der fx \u{201D}sommer 2026\u{201D}, er de nye priser ikke meldt ud endnu.")
            }
        }
        .navigationTitle("Nettariffer").navigationBarTitleDisplayMode(.inline).monospacedDigit()
    }
}

struct TariffRow: View {
    let row: Forecast.Overview.Row, note: String?
    var mine = false
    static let cell: CGFloat = 54
    /// Farven følger prisen og ikke kolonnen, så man kan se, at spids om vinteren er det dyre
    static func color(_ ore: Double) -> Color {
        switch ore {
        case ..<15: Color(red: 0.16, green: 0.50, blue: 0.30)
        case ..<30: Color(red: 0.34, green: 0.47, blue: 0.20)
        case ..<60: Color(red: 0.50, green: 0.42, blue: 0.12)
        case ..<100: Color(red: 0.60, green: 0.33, blue: 0.10)
        default: Color(red: 0.62, green: 0.20, blue: 0.16)
        }
    }
    var body: some View {
        let small = [note, row.note.isEmpty ? nil : row.note].compactMap { $0 }.joined(separator: ", ")
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.n).font(.subheadline.weight(mine || note != nil ? .bold : .regular))
                if !small.isEmpty { Text(small).font(.caption2).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(row.p.enumerated()), id: \.offset) { _, x in
                Text("\(Int(x.rounded()))").font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: Self.cell, height: 32).background(Self.color(x), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.n). Lav \(Int(row.p[0].rounded())), høj \(Int(row.p[1].rounded())), spids \(Int(row.p[2].rounded())) øre. \(small)")
    }
}
