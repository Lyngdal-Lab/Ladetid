// Arket "Find din bil". Selve søgningen ligger i Bilsoeg.swift.
import SwiftUI

struct CarSearch: View {
    let choose: (Car) -> Void
    @Environment(\.dismiss) var dismiss
    @State var text = ""
    @State var typing = true
    @State var list = CarList.shared
    @State var open: String?  // den model, der er foldet ud. Den øverste er det fra starten

    var body: some View {
        let groups = list.search(text), asked = !text.trimmingCharacters(in: .whitespaces).isEmpty
        NavigationStack {
            List {
                if !asked {
                    Section { Text("Skriv mærke, model eller begge dele. Det gør ikke noget, hvis det er stavet forkert.").foregroundStyle(.secondary) }
                } else if groups.isEmpty {
                    Section { Text("Ingen biler passer. Prøv kun med modellen, eller gå tilbage, og skriv batteriets størrelse selv.").foregroundStyle(.secondary) }
                }
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    let single = g.cars.count == 1, shown = !single && (open ?? groups[0].id) == g.id
                    Section {
                        Button { if single { pick(g.cars[0].car) } else { withAnimation(.snappy) { open = shown ? "" : g.id } } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.title).font(.headline)
                                    if single, !g.cars[0].car.variant.isEmpty { Text(g.cars[0].car.variant).font(.subheadline).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                Text(single ? size(g.cars[0].car) : "\(g.cars.count) batterier").foregroundStyle(.secondary)
                                if !single { Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary).rotationEffect(.degrees(shown ? 180 : 0)) }
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("bil-\(i)")
                        if shown {
                            ForEach(Array(g.cars.enumerated()), id: \.element.car.id) { k, x in
                                Button { pick(x.car) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(x.car.variant.isEmpty ? x.car.years.capFirst : x.car.variant)
                                            if !x.car.variant.isEmpty { Text(x.car.years.capFirst).font(.subheadline).foregroundStyle(.secondary) }
                                        }
                                        Spacer()
                                        Text(size(x.car)).fontWeight(.semibold).monospacedDigit()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .listRowBackground(g.mixed && g.hit(k) ? Color.green.opacity(0.22) : nil)
                                .accessibilityIdentifier("batteri-\(i)-\(k)")
                            }
                        }
                    }
                    .tint(.primary)
                }
            }
            .listSectionSpacing(10)
            .searchable(text: $text, isPresented: $typing, placement: .navigationBarDrawer(displayMode: .always), prompt: "Fx id4 eller model 3")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .onChange(of: text) { open = nil }
            .navigationTitle("Find din bil").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Luk") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .task { if await CarList.refresh(WEB) { list = CarList.shared } }
    }

    func size(_ c: Car) -> String { c.kwh.formatted(.number.locale(Locale(identifier: "da_DK"))) + " kWh" }
    func pick(_ c: Car) { choose(c); dismiss() }
}
