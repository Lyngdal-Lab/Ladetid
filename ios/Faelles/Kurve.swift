// Den lysende kurve og dens farver. Bruges af både telefonen, iPad og uret.
import SwiftUI

let BOLT = Color(red: 1, green: 0.88, blue: 0.30)  // lynet fra ikonet

/// En blød kurve gennem alle punkterne. Den svinger aldrig over eller under de rigtige priser (monoton interpolation, Fritsch-Carlson)
func curve(_ p: [CGPoint]) -> Path {
    var path = Path()
    guard let first = p.first else { return path }
    path.move(to: first)
    guard p.count > 1 else { return path }
    let m = zip(p, p.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
    let t = p.indices.map { i -> CGFloat in
        if i == 0 { return m[0] }
        if i == p.count - 1 { return m[i - 1] }
        return m[i - 1] * m[i] <= 0 ? 0 : 2 * m[i - 1] * m[i] / (m[i - 1] + m[i])
    }
    for i in 0..<p.count - 1 {
        let h = (p[i + 1].x - p[i].x) / 3
        path.addCurve(to: p[i + 1], control1: CGPoint(x: p[i].x + h, y: p[i].y + t[i] * h), control2: CGPoint(x: p[i + 1].x - h, y: p[i + 1].y - t[i + 1] * h))
    }
    return path
}
extension Path {
    /// Fortsætter med en kurve til uden at løfte pennen, så de to tilsammen kan fyldes ud
    mutating func addPath(_ other: Path, joined: Bool) {
        other.forEach { e in
            switch e {
            case .move(let to), .line(let to): addLine(to: to)
            case .curve(let to, let a, let b): addCurve(to: to, control1: a, control2: b)
            case .quadCurve(let to, let a): addQuadCurve(to: to, control: a)
            case .closeSubpath: closeSubpath()
            }
        }
    }
}

/// Glidende farve fra billig til dyr: grøn, gul, orange, rød. Samme toner som symbolerne i Level
func barColor(_ price: Double) -> Color {
    let stops: [(Double, [Double])] = [(0.5, [0.45, 0.88, 0.55]), (1.4, [1, 0.86, 0.32]), (2.6, [1, 0.62, 0.30]), (3.6, [1, 0.38, 0.32])]
    guard price > stops[0].0 else { return rgb(stops[0].1) }
    for (a, b) in zip(stops, stops.dropFirst()) where price <= b.0 {
        let t = (price - a.0) / (b.0 - a.0)
        return rgb(zip(a.1, b.1).map { $0 + ($1 - $0) * t })
    }
    return rgb(stops.last!.1)
}
private func rgb(_ c: [Double]) -> Color { Color(red: c[0], green: c[1], blue: c[2]) }

/// Hele kroner eller kWh, uden decimaler
func whole(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "da_DK"))) }
