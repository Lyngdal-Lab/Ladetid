// Brugerens steder, gemt på telefonen. Ligger i et fælles rum (App Group), så både appen og widgetten kan læse dem.
import Foundation

struct SavedPlaces: Codable {
    var list: [Place], current: UUID, welcomed: Bool

    // Skal passe med "group." i project.yml
    static let group = "group.dk.lyngdallab.ladetid"
    private static let key = "steder"
    private static let shared = UserDefaults(suiteName: group)

    /// nil = appen har ikke været åbnet endnu. Den første testudgave gemte kun i appens eget rum, så det læses som reserve
    static func load() -> SavedPlaces? {
        for box in [shared, .standard] {
            if let d = box?.data(forKey: key), let s = try? JSONDecoder().decode(SavedPlaces.self, from: d), !s.list.isEmpty { return s }
        }
        return nil
    }
    func save() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        Self.shared?.set(d, forKey: Self.key)
        UserDefaults.standard.set(d, forKey: Self.key)
    }
}
