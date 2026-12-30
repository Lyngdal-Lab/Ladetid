// "Anbefal Ladetid til en ven": åbner telefonens delemenu med en færdig tekst og et link til appen.
// Man vælger selv, om den skal sendes som besked, mail eller andet, og til hvem. Appen får intet at vide om det.
import SwiftUI

/// Appens side i App Store. Tallet er Apples nummer for Ladetid
let STORE = URL(string: "https://apps.apple.com/dk/app/id6852688027")!
let INVITE = "Prøv Ladetid. Den viser elprisen time for time og finder de billigste timer at lade i. Prognosen for den næste uge bygger på maskinlæring og flere års data og er valideret mod de rigtige priser. Den er gratis og uden reklamer."

struct Recommend: View {
    var body: some View {
        ShareLink(item: STORE, subject: Text("Ladetid"), message: Text(INVITE)) {
            Label("Anbefal Ladetid til en ven", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
        }
    }
}
