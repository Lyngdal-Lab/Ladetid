// Hvilke varsler skal telefonen give, og hvornår? Kun regnestykket. Selve beskederne sendes fra App/Varsler.swift.
import Foundation

struct Notice: Identifiable, Equatable {
    let id: String, fire: Date, title: String, body: String
}

/// Varslet kommer en time før. Ligger det mellem kl. 21 og 8, kommer det i stedet kl. 20 om aftenen, mens man er vågen og kan nå at sætte bilen til
func noticeTime(_ start: Date) -> Date {
    let t = start.addingTimeInterval(-3600), h = dk.component(.hour, from: t)
    if (8..<21).contains(h) { return t }
    let evening = h < 8 ? dk.date(byAdding: .day, value: -1, to: t)! : t
    return dk.date(bySettingHour: 20, minute: 0, second: 0, of: evening)!
}

/// De kommende varsler for ét sted. fire kan være overstået, hvis tidspunktet først lige er blevet det bedste
/// good: ugens bedste ladetid, den samme som øverst på forsiden. high: timer over grænsen limit, højst ét varsel pr. døgn
func notices(_ f: Forecast, place: Place, good: Bool, high: Bool, limit: Double, now: Date) -> [Notice] {
    guard let s = Snapshot(f, place: place, at: now) else { return [] }
    var out: [Notice] = []
    /// "i nat kl. 00–06", set fra det øjeblik, varslet kommer
    func when(_ start: Date, _ end: Date) -> String {
        let fire = noticeTime(start), span = "\(two(dk.component(.hour, from: start)))–\(two(dk.component(.hour, from: end)))"
        let night = dk.component(.hour, from: start) < 6 || dk.component(.hour, from: start) >= 22
        return (night ? "i nat" : dk.isDate(start, inSameDayAs: fire) ? "i dag" : "i morgen") + " kl. " + span
    }
    // "Prognose" står først, for telefonen klipper slutningen af
    let unsure = " Lavet \(dk.component(.day, from: now))/\(dk.component(.month, from: now)), så åbn appen for de nyeste priser."

    // Er der en frist, er det ikke nødvendigvis ugens billigste tidspunkt
    let why = s.maybe != nil ? "Billigst af de priser, der er kendt." : place.deadline(at: now).map { "Billigst, når \(place.hasCar ? "bilen" : "det") skal være \(place.hasCar ? "klar" : "færdigt") \(dayNameLong($0, from: noticeTime(s.best?.start ?? now))) kl. \(two(dk.component(.hour, from: $0)))." } ?? "Ugens billigste tidspunkt."

    if good, let b = s.best, b.start > now {
        let ca = b.known ? "" : "ca. ", kwh = place.kwh
        let cost = place.hasCar ? ", i alt \(ca)\(Int((b.price * kwh).rounded())) kr for \(Int(kwh.rounded())) kWh" : ""
        out.append(Notice(id: "lad-\(Int(b.start.timeIntervalSince1970))", fire: noticeTime(b.start),
                          title: (place.hasCar ? "Lad bilen " : "Billig strøm ") + when(b.start, b.end),
                          body: (b.known ? "" : "Prognose: ") + "\(ca)\(kr(b.price)) kr/kWh\(cost). \(why)" + (b.known ? "" : unsure)))
    }
    if high {
        for (_, day) in Dictionary(grouping: s.hours, by: { dk.startOfDay(for: $0.start) }) {
            let h = day.sorted { $0.start < $1.start }
            // Døgnets dyreste time og de timer omkring den, der også er over grænsen
            guard let top = h.indices.max(by: { h[$0].price < h[$1].price }), h[top].price >= limit else { continue }
            var a = top, z = top
            while a > 0, h[a - 1].price >= limit { a -= 1 }
            while z < h.count - 1, h[z + 1].price >= limit { z += 1 }
            guard h[a].start > now else { continue }  // den er allerede begyndt
            let known = h[a...z].allSatisfy(\.known)
            out.append(Notice(id: "dyr-\(Int(h[a].start.timeIntervalSince1970))", fire: noticeTime(h[a].start),
                              title: "Dyr strøm " + when(h[a].start, h[z].start.addingTimeInterval(3600)),
                              body: "\(known ? "Op til " : "Prognose: op til ca. ")\(kr(h[top].price)) kr/kWh. Vent med det, der kan vente." + (known ? "" : unsure)))
        }
    }
    return out.sorted { $0.fire < $1.fire }
}
