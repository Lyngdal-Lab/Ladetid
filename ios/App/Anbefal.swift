// "Anbefal Ladetid til en ven": åbner en færdig besked med et link til appen. Man vælger selv, hvem den skal sendes til.
// Appen ser ikke kontakter og får kun at vide, at vinduet er lukket igen.
import MessageUI
import SwiftUI

/// Appens side i App Store. Tallet er Apples nummer for Ladetid
let STORE = URL(string: "https://apps.apple.com/dk/app/id6852688027")!
let INVITE = "Prøv Ladetid. Den viser elprisen time for time og finder de billigste timer at lade i. Prognosen for den næste uge bygger på maskinlæring og flere års data og er valideret mod de rigtige priser. Den er gratis og uden reklamer."

struct Recommend: View {
    @State private var writing = false
    var body: some View {
        // Kan enheden ikke sende beskeder, som fx mange iPads, vises delemenuen i stedet
        if MFMessageComposeViewController.canSendText() {
            Button { writing = true } label: { label }
                .sheet(isPresented: $writing) { Message(text: INVITE + "\n" + STORE.absoluteString) { writing = false }.ignoresSafeArea() }
        } else {
            ShareLink(item: STORE, message: Text(INVITE)) { label }
        }
    }
    var label: some View { Label("Anbefal Ladetid til en ven", systemImage: "message").frame(maxWidth: .infinity) }
}

/// Apples eget beskedvindue
struct Message: UIViewControllerRepresentable {
    let text: String, done: () -> Void
    func makeCoordinator() -> Closer { Closer(done: done) }
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let v = MFMessageComposeViewController()
        v.body = text
        v.messageComposeDelegate = context.coordinator
        return v
    }
    func updateUIViewController(_ v: MFMessageComposeViewController, context: Context) {}

    final class Closer: NSObject, MFMessageComposeViewControllerDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func messageComposeViewController(_ v: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) { done() }
    }
}
