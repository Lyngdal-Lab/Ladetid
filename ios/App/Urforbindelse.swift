// Sender brugerens steder til Apple Watch. Uret henter selv priserne, så det er kun valgene, der skal med.
import Foundation
import WatchConnectivity

final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    /// Kaldes, når appen starter. Uden et parret ur sker der ikke noget
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    /// Kaldes, hver gang et valg bliver ændret. Systemet gemmer det nyeste og giver det til uret, når det kan nås
    func send(_ s: SavedPlaces? = SavedPlaces.load()) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isWatchAppInstalled,
              let s, s.welcomed, let d = try? JSONEncoder().encode(s) else { return }
        try? WCSession.default.updateApplicationContext(["steder": d])
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { send() }
    func sessionWatchStateDidChange(_ session: WCSession) { send() }  // fx når appen lige er lagt på uret
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }  // man har skiftet til et andet ur
}
