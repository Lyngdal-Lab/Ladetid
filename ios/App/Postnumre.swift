// Netselskab ud fra postnummeret. Reserven, når Green Power Denmarks opslag er nede.
import Foundation

private final class Here {}

/// De mulige netselskaber for et postnummer, det mest sandsynlige først. Listen er netselskaber.txt
func nearbyGrids(_ zip: String) -> [String] {
    guard let z = Int(zip), let u = Bundle(for: Here.self).url(forResource: "netselskaber", withExtension: "txt"), let list = try? String(contentsOf: u, encoding: .utf8) else { return [] }
    for line in list.split(separator: "\n") where !line.hasPrefix("#") {
        let p = line.split(separator: " ").map(String.init)
        if p.count >= 2, let a = Int(p[0]), let b = Int(p[1]), (a...b).contains(z) { return Array(p.dropFirst(2)) }
    }
    return []
}

/// "N1 (131)" -> "N1". Områderne har samme nettarif
func plainName(_ s: String) -> String { s.replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression) }
