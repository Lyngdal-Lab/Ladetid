// Appens start, websiden med alle detaljer og eksemplerne på widgetten. Selve forsiden ligger i Forside.swift.
import SwiftUI
import WebKit

@main
struct LadetidApp: App {
    var body: some Scene { WindowGroup { Front() } }
}

/// Ladetid fra nettet. Her ligger alt det, forsiden ikke viser: historik, hvor god prognosen er, og hvilke data den bruger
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
    @State var forecast: Forecast?
    @State var mode: Mode = ProcessInfo.processInfo.arguments.contains("-dage") ? .days : ProcessInfo.processInfo.arguments.contains("-doegn") ? .blocks : .hours
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Widget").font(.largeTitle.bold())
                if let f = forecast, let s = Snapshot(f, place: Place(), at: .now) {
                    MediumCard(s: s, mode: mode) { m, label in AnyView(Button { mode = m } label: { label }.buttonStyle(.plain)) }
                        .padding(16).frame(width: 364, height: 170).background(Sky(price: s.now)).clipShape(RoundedRectangle(cornerRadius: 26))
                    HStack(spacing: 24) {
                        SmallCard(s: s).padding(16).frame(width: 170, height: 170).background(Sky(price: s.now)).clipShape(RoundedRectangle(cornerRadius: 26))
                        if let e = Snapshot(f, place: Place(name: "Sommerhus", grid: "5790000705184"), at: .now) {
                            SmallCard(s: e).padding(16).frame(width: 170, height: 170).background(Sky(price: e.now)).clipShape(RoundedRectangle(cornerRadius: 26))
                        }
                    }
                } else {
                    ProgressView()
                }
                Text("Hold fingeren på et tomt sted på hjemmeskærmen, tryk på Rediger, Tilføj widget, og søg efter Ladetid.").foregroundStyle(.secondary)
            }
            .padding(19)
        }
        .task { forecast = await Store.load() }
    }
}
