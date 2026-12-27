// Appens start, websiden med alle detaljer og eksemplerne på widgetten. Selve forsiden ligger i Forside.swift.
import SwiftUI
import WebKit

@main
struct LadetidApp: App {
    var body: some Scene { WindowGroup { Front() } }
}

/// Ladetid fra nettet, med historik og alle detaljer
struct Web: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView()
        w.load(URLRequest(url: url))
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}
}

/// Eksempler på widgetten med dagens rigtige priser
struct Gallery: View {
    let places: [Place]
    @State var forecast: Forecast?
    @State var shown = 0  // stedet i den brede widget
    @State var mode: Mode = ProcessInfo.processInfo.arguments.contains("-dage") ? .days : ProcessInfo.processInfo.arguments.contains("-doegn") ? .blocks : .hours
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Widget").font(.largeTitle.bold())
                if let f = forecast, let s = Snapshot(f, place: places[shown], at: .now), let first = Snapshot(f, place: places[0], at: .now) {
                    let next: PlaceButton? = places.count < 2 ? nil : { label in AnyView(Button { shown = (shown + 1) % places.count } label: { label }.buttonStyle(.plain)) }
                    MediumCard(s: s, mode: mode, place: next) { m, label in AnyView(Button { mode = m } label: { label }.buttonStyle(.plain)) }
                        .padding(16).frame(width: 364, height: 170).background(Sky(price: s.now)).clipShape(RoundedRectangle(cornerRadius: 26))
                    HStack(spacing: 24) {
                        SmallCard(s: first).padding(16).frame(width: 170, height: 170).background(Sky(price: first.now)).clipShape(RoundedRectangle(cornerRadius: 26))
                        if places.count > 1, let e = Snapshot(f, place: places[1], at: .now) {
                            SmallCard(s: e).padding(16).frame(width: 170, height: 170).background(Sky(price: e.now)).clipShape(RoundedRectangle(cornerRadius: 26))
                        }
                    }
                } else {
                    ProgressView()
                }
                Text("Hold fingeren på et tomt sted på hjemmeskærmen, tryk på Rediger, Tilføj widget, og søg efter Ladetid. Har du flere steder, så tryk på navnet i widgetten for at skifte.").foregroundStyle(.secondary)
            }
            .padding(19)
        }
        .task { forecast = await Store.load() }
    }
}
