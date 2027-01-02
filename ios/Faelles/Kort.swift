// Tegningen af widgetten. Ligger for sig selv, så appen kan vise den samme tegning som eksempel.
import SwiftUI

enum Mode: String { case hours, blocks, days }

/// Symbol og farve for en pris: blad = billig, lyn = middel, flamme = dyr, trekant = meget dyr
struct Level {
    let symbol: String, color: Color, sky: [Color]
    let word: String  // forklarer farven med ord på forsiden
    init(_ p: Double) {
        switch p {
        case ..<PRICE_LOW:
            word = "Billig"
            (symbol, color) = ("leaf.fill", Color(red: 0.55, green: 0.93, blue: 0.62))
            sky = [Color(red: 0.13, green: 0.47, blue: 0.33), Color(red: 0.06, green: 0.32, blue: 0.23)]
        case ..<PRICE_HIGH:
            word = "Middel"
            (symbol, color) = ("bolt.fill", Color(red: 1, green: 0.84, blue: 0.30))
            sky = [Color(red: 0.36, green: 0.43, blue: 0.51), Color(red: 0.24, green: 0.30, blue: 0.38)]
        case ..<PRICE_EXTREME:
            word = "Dyr"
            (symbol, color) = ("flame.fill", Color(red: 1, green: 0.66, blue: 0.35))
            sky = [Color(red: 0.72, green: 0.34, blue: 0.12), Color(red: 0.48, green: 0.17, blue: 0.11)]
        default:
            word = "Meget dyr"
            (symbol, color) = ("exclamationmark.triangle.fill", Color(red: 1, green: 0.80, blue: 0.35))
            sky = [Color(red: 0.56, green: 0.16, blue: 0.17), Color(red: 0.34, green: 0.07, blue: 0.11)]
        }
    }
}

struct Sky: View {
    let price: Double
    var body: some View { LinearGradient(colors: Level(price).sky, startPoint: .top, endPoint: .bottom) }
}

/// Knappen til at skifte visning. Widgetten bruger en AppIntent og appen en almindelig handling.
typealias ModeButton = (Mode, AnyView) -> AnyView

/// Knappen til at skifte sted. nil = der er kun ét sted, og så vises navnet uden pil
typealias PlaceButton = (AnyView) -> AnyView

/// Stedets navn i widgetten. Er der flere steder, kan man trykke på det og skifte til det næste
struct PlaceName: View {
    let name: String, size: CGFloat
    let button: PlaceButton?
    var body: some View {
        let title = Text(name).font(.system(size: size, weight: .semibold)).lineLimit(1)
        if let button {
            button(AnyView(
                HStack(spacing: 4) {
                    title
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: size * 0.65, weight: .semibold)).opacity(0.75)
                }
                .padding(10).contentShape(Rectangle())  // større felt at ramme med fingeren
                .accessibilityElement(children: .ignore).accessibilityLabel("\(name), skift sted")))
            .padding(-10)  // men navnet skal blive stående samme sted
        } else {
            title
        }
    }
}

/// Den brede widget
struct MediumCard: View {
    let s: Snapshot
    let mode: Mode
    var place: PlaceButton? = nil
    let button: ModeButton

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: -3) {
                    PlaceName(name: s.place.name, size: 16, button: place).zIndex(1)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(kr(s.now)).font(.system(size: 34, weight: .light))
                        Text("kr/kWh").font(.system(size: 12, weight: .medium)).opacity(0.75)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 5) {
                    if let b = s.best {
                        Label("\(dayName(b.start, from: s.date).capFirst) \(b.span)", systemImage: "powerplug.fill")
                            .labelStyle(Tight())
                            .font(.system(size: 14, weight: .semibold))
                            .accessibilityLabel("Lad \(dayName(b.start, from: s.date)) klokken \(b.span)")
                    }
                    Text("H: \(kr(s.high))  L: \(kr(s.low))").font(.system(size: 13, weight: .medium)).opacity(0.85)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                if mode == .blocks {
                    ForEach(s.blocks) { b in
                        column(timeSpan(b.start, b.end), b.price, known: b.known, change: b.id == firstForecast(s.blocks.prefix(7), \.known),
                               best: s.best.map { $0.start < b.end && b.start < $0.end } ?? false)
                    }
                } else if mode == .hours {
                    ForEach(s.hours.prefix(7)) { h in
                        column(h.id == s.hours[0].id ? "Nu" : two(h.hour), h.price, known: h.known, change: h.id == firstForecast(s.hours.prefix(7), \.known),
                               best: s.best.map { $0.hour <= h.start && h.start < $0.end } ?? false)
                    }
                } else {
                    ForEach(s.days.prefix(7)) { d in
                        column(dayName(d.start, from: s.date, short: true).capFirst, d.price, known: d.known, change: d.id == firstForecast(s.days.prefix(7), \.known),
                               best: s.best.map { dk.isDate($0.start, inSameDayAs: d.start) } ?? false)
                    }
                }
            }
            .padding(.horizontal, -6)
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                tab("Timer", .hours)
                tab("Døgn", .blocks)
                tab("Dage", .days)
            }
            .padding(2)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .foregroundStyle(.white)
        .monospacedDigit()
    }

    /// Én kolonne: tid, symbol og pris. Prognosen begynder ved en stiplet streg, som i grafen i appen, og står med tyndere skrift.
    /// Ladetidspunktet får en lys ramme.
    func column(_ title: String, _ price: Double, known: Bool, change: Bool, best: Bool) -> some View {
        let l = Level(price)
        return VStack(spacing: 3) {
            Text(title).font(.system(size: 11, weight: .semibold)).opacity(best ? 1 : 0.7)
            Image(systemName: best ? "powerplug.fill" : l.symbol).font(.system(size: 15)).foregroundStyle(best ? .white : l.color).frame(height: 18)
            Text(kr(price)).font(.system(size: 13, weight: known ? .semibold : .regular)).opacity(known || best ? 1 : 0.85)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(.white.opacity(best ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topLeading) {
            if change {
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.clear).frame(width: 1).overlay {
                        GeometryReader { g in
                            Path { p in p.move(to: CGPoint(x: 0.5, y: -9)); p.addLine(to: CGPoint(x: 0.5, y: g.size.height)) }
                                .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
                        }
                    }
                    Text("Prognose").font(.system(size: 9, weight: .semibold)).opacity(0.85).fixedSize().offset(x: 5, y: -10)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(kr(price)) kroner\(known ? "" : ", prognose")\(best ? ", bedste ladetid" : "")")
    }

    func tab(_ title: String, _ m: Mode) -> some View {
        button(m, AnyView(
            Text(title).font(.system(size: 12, weight: .semibold))
                .opacity(m == mode ? 1 : 0.7)
                .frame(maxWidth: .infinity).frame(height: 22)
                .background(.white.opacity(m == mode ? 0.22 : 0), in: Capsule())
                .contentShape(Capsule())))
    }
}

/// Den lille widget: kun prisen nu og hvornår man skal lade
struct SmallCard: View {
    let s: Snapshot
    var place: PlaceButton? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                PlaceName(name: s.place.name, size: 15, button: place)
                Spacer()
                Image(systemName: Level(s.now).symbol).foregroundStyle(Level(s.now).color)
            }
            Text(kr(s.now)).font(.system(size: 40, weight: .light))
            Text("kr/kWh nu").font(.system(size: 12, weight: .medium)).opacity(0.75)
            Spacer()
            if let b = s.best {
                Label("Lad \(dayName(b.start, from: s.date))", systemImage: "powerplug.fill").labelStyle(Tight()).font(.system(size: 13, weight: .medium))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("kl. \(b.span)").font(.system(size: 17, weight: .semibold))
                    if !b.known { Text("prognose").font(.system(size: 11, weight: .medium)).opacity(0.75) }
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(.white)
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Symbol og tekst tæt sammen
struct Tight: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 5) { c.icon; c.title } }
}
