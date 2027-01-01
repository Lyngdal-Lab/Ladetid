// Søgning i billisten (biler.txt). Tåler stavefejl, omvendt rækkefølge, sammenskrevne ord og halve ord: "enjaq skoda", "telsa modle 3", "id4".
// Alt foregår på telefonen. Prøves med Test/bilsoegninger.txt.
import Foundation

struct Car: Identifiable {
    let id: Int, brand: String, model: String, variant: String, from: Int, to: Int, kwh: Double
    let words: [(word: Int, weight: Double)]  // pladser i CarList.words. Model vejer mest, så mærke, udgave og andre navne
    let popular: Int?  // plads på listen over de mest udbredte
    var title: String { brand + " " + model }
    var name: String { title + (variant.isEmpty ? "" : ", " + variant) }
    var years: String { to == 9999 ? "fra \(from)" : from == to ? "\(from)" : "\(from)–\(to)" }
}
struct CarGroup: Identifiable {
    let title: String
    var cars: [(car: Car, score: Double)]
    var id: String { title }
    /// Passer udgaven lige så godt som den bedste? Bruges til at fremhæve den, når man har skrevet årgang eller udgave
    func hit(_ i: Int) -> Bool { cars[i].score > cars.map(\.score).max()! - 0.3 }
    var mixed: Bool { !cars.indices.allSatisfy(hit) }
}

final class CarList {
    static let shared = CarList(Bundle.main)
    private(set) var cars: [Car] = []
    private var words: [[UInt8]] = []  // alle forskellige ord i listen, så hvert ord kun skal sammenlignes én gang
    private let synonyms = ["vw": "volkswagen", "folkevogn": "volkswagen", "folkevognen": "volkswagen", "merc": "mercedes", "mb": "mercedes", "benz": "mercedes", "bimmer": "bmw", "ssangyong": "kgm"]
    private let filler = Set("bil bilen elbil elbilen min en et den ny nye gammel med og fra til kwh batteri electric electrisk el elektrisk aargang argang edition".split(separator: " ").map(String.init))
    private let top = ["Tesla Model Y", "Volkswagen ID.4", "Skoda Enyaq", "Tesla Model 3", "Volkswagen ID.3", "Audi Q4 e-tron", "Skoda Elroq", "Mercedes EQA", "Cupra Born", "Toyota bZ4X", "Hyundai Kona Electric", "Polestar 2", "Mercedes EQB", "Volkswagen ID. Buzz", "BMW iX3", "Volvo XC40", "Volkswagen ID.5", "Volkswagen ID.7", "Mini Cooper SE", "BMW iX1"]

    init(_ bundle: Bundle) {
        guard let u = bundle.url(forResource: "biler", withExtension: "txt"), let t = try? String(contentsOf: u, encoding: .utf8) else { return }
        var place: [String: Int] = [:]
        for l in t.split(separator: "\n") where !l.hasPrefix("#") {
            let f = l.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 6, let kwh = Double(f[4]) else { continue }
            let y = f[3].split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }, from = y[0] ?? 0
            var w: [(Int, Double)] = []
            for (s, v) in [(f[0], 3.0), (f[1], 4), (f[2], 1.6), (f[5], 1.2), (f[4], 1)] {
                for x in Self.split(s) {
                    let i = place[x] ?? words.count
                    if i == words.count { place[x] = i; words.append(Array(x.utf8)) }
                    w.append((i, v))
                }
            }
            cars.append(Car(id: cars.count, brand: f[0], model: f[1], variant: f[2], from: from, to: y.count > 1 ? y[1] ?? 9999 : from, kwh: kwh,
                            words: w.map { (word: $0.0, weight: $0.1) }, popular: top.firstIndex(of: f[0] + " " + f[1])))
        }
    }

    /// "ID.4" -> id 4, "Škoda" -> skoda, "e-208" -> e 208, "77,4" -> 77.4
    static func split(_ s: String) -> [String] {
        let t = s.lowercased().replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "ø", with: "o").replacingOccurrences(of: "å", with: "aa")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let c = Array(t.utf8)
        func digit(_ i: Int) -> Bool { i < c.count && (48...57).contains(c[i]) }
        func letter(_ i: Int) -> Bool { i < c.count && (97...122).contains(c[i]) }
        var out: [String] = [], i = 0
        while i < c.count {
            let a = i
            if digit(i) {
                while digit(i) { i += 1 }
                if i < c.count, c[i] == 46 || c[i] == 44, digit(i + 1) {  // punktum eller komma
                    i += 1
                    while digit(i) { i += 1 }
                }
            } else if letter(i) {
                while letter(i) { i += 1 }
            } else { i += 1; continue }
            out.append(String(decoding: c[a..<i], as: UTF8.self).replacingOccurrences(of: ",", with: "."))
        }
        return out
    }

    /// Antal tastefejl mellem to ord. To ombyttede bogstaver tæller som én. begin: mål kun mod begyndelsen af b
    private func typos(_ a: [UInt8], _ b: [UInt8], begin: Bool = false) -> Int {
        var older: [Int] = [], old = Array(0...b.count)
        for i in 1...a.count {
            var r = [i]
            for j in 1...b.count {
                var v = min(old[j] + 1, r[j - 1] + 1, old[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, older[j - 2] + 1) }
                r.append(v)
            }
            older = old; old = r
        }
        return begin ? old.min()! : old[b.count]
    }
    /// 0-1: hvor godt passer det, man har skrevet (q), til et ord i listen (w)?
    private func match(_ q: [UInt8], _ w: [UInt8]) -> Double {
        if q == w { return 1 }
        let number = { (c: UInt8) in (48...57).contains(c) }
        if number(q[0]) || number(w[0]) {  // tal skal passe. "77" må gerne finde 77.4
            return number(w[0]) && w.starts(with: q) && w.count - q.count <= (q.count > 1 ? 2 : 0) ? 0.7 : 0
        }
        if w.starts(with: q) { return q.count > 1 ? 0.82 + 0.15 * Double(q.count) / Double(w.count) : 0.5 }
        if q.count < 4 || w.count < 4 { return 0 }
        let allowed = q.count >= 8 ? 3 : q.count >= 6 ? 2 : 1, whole = typos(q, w)
        if whole <= allowed { return 0.8 - 0.13 * Double(whole) }
        guard q.count < w.count, q[0] == w[0] else { return 0 }
        let half = typos(q, w, begin: true)
        return half <= min(allowed, 2) ? 0.62 - 0.13 * Double(half) : 0
    }

    func search(_ text: String) -> [CarGroup] {
        var q = Self.split(text).map { synonyms[$0] ?? $0 }.filter { !filler.contains($0) }
        let letters = words.filter { $0.count >= 2 && !(48...57).contains($0[0]) }
        // "skodaenyaq" -> skoda enyaq
        q = q.flatMap { w -> [String] in
            let u = Array(w.utf8)
            guard u.count >= 5, !(48...57).contains(u[0]), !letters.contains(where: { match(u, $0) > 0.5 }) else { return [w] }
            for i in 2..<(u.count - 1) {
                let a = String(decoding: u[..<i], as: UTF8.self), b = Array(u[i...])
                guard synonyms[a] != nil || letters.contains(Array(u[..<i])) else { continue }
                if letters.contains(where: { match(b, $0) > 0.5 }) { return [synonyms[a] ?? a, String(decoding: b, as: UTF8.self)] }
            }
            return [w]
        }
        guard !q.isEmpty else { return [] }
        let fits = q.map { w in words.map { match(Array(w.utf8), $0) } }
        let years = q.map { w in Int(w).flatMap { (2008...2035).contains($0) ? $0 : nil } }
        var found: [(score: Double, car: Car)] = []
        for c in cars {
            var score = 0.0, hits = 0, missing = 0, used = Set<Int>()
            for (k, fit) in fits.enumerated() {
                var best = 0.0, at = -1
                for (i, w) in c.words.enumerated() where !used.contains(i) {
                    let v = fit[w.word] * w.weight
                    if v > best { best = v; at = i }
                }
                if at >= 0 { score += best; hits += 1; used.insert(at) }
                else if let y = years[k] { if (c.from...c.to).contains(y) { score += 1.5; hits += 1 } else { score -= 3 } }
                else { missing += 1 }
            }
            guard hits > 0, missing <= hits - (q.count > 1 ? 1 : 0), q.count > 1 || missing == 0 else { continue }
            score -= Double(missing) * 2.5
            // Ord i modelnavnet, man ikke har skrevet, trækker lidt ned, så ID.3 kommer før ID.3 Neo
            score -= 0.3 * Double(c.words.enumerated().filter { $1.weight == 4 && !used.contains($0) }.count)
            if let p = c.popular { score += 0.6 - 0.02 * Double(p) }
            found.append((score, c))
        }
        found.sort { ($0.score, $1.car.id) > ($1.score, $0.car.id) }
        var out: [CarGroup] = []
        for f in found {
            if f.score < found[0].score * 0.55 { break }
            if let i = out.firstIndex(where: { $0.title == f.car.title }) { out[i].cars.append((f.car, f.score)) }
            else { out.append(CarGroup(title: f.car.title, cars: [(f.car, f.score)])) }
        }
        return out.prefix(8).map { g in
            var g = g
            g.cars.sort { ($0.car.from, $0.car.kwh) < ($1.car.from, $1.car.kwh) }
            return g
        }
    }
}
