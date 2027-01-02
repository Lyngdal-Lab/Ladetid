# Tekster til App Store

Tallet i parentes er Apples grænse for antal tegn. Søgeord måles i bytes, så æ, ø og å tæller for to. Supportside og privatlivspolitik ligger i `docs/` på grenen main.

## Navn (30)

Ladetid: elpris og prognose

## Undertitel (30)

Billig strøm til elbilen

## Kampagnetekst (170)

Se elprisen time for time og en prognose for resten af ugen. Find det billigste tidspunkt til at lade bilen, og få besked på telefonen. Gratis, uden reklamer og login.

## Søgeord (100 bytes)

strømpris,elbil,opladning,oplader,ladeboks,spotpris,timepris,tarif,kWh,elnet,DK1,DK2,uge,billigst

## Beskrivelse (4000)

Skal du lade i nat eller vente til torsdag? Ladetid viser elprisen time for time og en prognose for resten af ugen, så du kan vælge det billigste tidspunkt. Også når du skal vaske tøj eller starte opvaskemaskinen.

SE HELE UGEN
Dagens priser er de rigtige priser fra elbørsen. Morgendagens priser kommer i løbet af eftermiddagen. Resten af ugen er en prognose, som blandt andet bygger på vejrudsigten og det forventede elforbrug.

FIND DEN BILLIGSTE LADETID
Vælg, hvor mange timer bilen skal lade, eller fra hvilken til hvilken procent, og hvornår den senest skal være klar. Så finder appen det billigste tidsrum. Søg din bil frem, så kender appen selv batteriets størrelse. Har du ikke elbil, finder den det billigste tidspunkt til vask, opvask og tørretumbling.

DIN PRIS, IKKE KUN SPOTPRISEN
Prisen er med moms, afgifter og dit netselskabs tarif. Skriv din adresse, så finder appen netselskabet. Du kan selv lægge elselskabets tillæg til. Abonnementer er ikke med.

VARSLER
Få besked, når ugens billigste ladetid nærmer sig, eller når prisen bliver høj. Telefonen laver varslerne selv, så der er ingen konto.

FLERE STEDER
Opret fx både hjemmet og sommerhuset. Tryk på navnet for at skifte, både i appen og i widgetten.

WIDGET, APPLE WATCH OG IPAD
Se prisen og den bedste ladetid på hjemmeskærmen, låseskærmen og urskiven. Appen er også lavet til iPad.

ÆRLIG OM USIKKERHEDEN
Appen viser, hvor sikker prognosen er, og hvor godt den har ramt de seneste dage, også når den har taget fejl.

UDEN LOGIN OG REKLAMER
Dine steder gemmes kun på dine egne enheder. Adressen bruges kun til at finde netselskabet og gemmes ikke i appen.

Ladetid er et privat hobbyprojekt og dækker Danmark. Prognosen er et bud og kan tage fejl. Det er altid regningen fra dit elselskab, der gælder.

## Nyt i denne version (4000)

FIND DIN BIL
Skriv din bil under Steder, så finder appen selv batteriets størrelse. Der er over 250 elbilmodeller på listen, og det gør ikke noget, hvis du staver forkert. Nye modeller kommer på listen hver uge, og søgningen foregår på din telefon.

FLERE LADEEFFEKTER
Vælg mellem flere ladeeffekter med én eller tre faser, eller skriv selv den, din bil eller lader viser. Så passer tiden bedre, også hvis du lader med fx 5,2 kW.

BEDRE RÅD
Appen foreslår kun at vente på en lavere pris, hvis der er nok at spare. Starter du opladningen nu, regner den fra lige nu og ikke fra timens begyndelse. Er det næste fredag og ikke i dag, står det nu tydeligt.

HELE UGEN
Bedste periode hver dag viser altid hele ugen, også når du har valgt, hvornår bilen skal være færdig.

KENDT PRIS ELLER PROGNOSE I WIDGETTEN
En stiplet streg viser, hvor de kendte priser holder op, og prognosen begynder. Den lille widget viser, når rådet bygger på en prognose.

NETTARIFFER
Har du TREFOR som netselskab, regner appen nu med, at den billige nattarif først begynder kl. 3. Under Om prognosen kan du se, hvad transporten af strøm koster hos netselskaberne, vinter og sommer. Dit eget er markeret.

FIND DIT NETSELSKAB
Svarer adresseopslaget ikke, foreslår appen de mulige netselskaber ud fra dit postnummer. Og det står tydeligere, at netselskabet ikke er det samme som dit elselskab.

RAMTE DEN?
Under Om prognosen kan du nu se, hvor meget appen ramte ved siden af hvert af de seneste 14 døgn, også de dårlige.

## Besked til Apples kontrol (App Review Notes)

Ladetid shows Danish electricity prices and a one-week price forecast. The app is in Danish and covers Denmark only.

PURPOSE AND AUDIENCE
Ladetid helps private households in Denmark use electricity when it is cheapest. Danish prices change every hour, and official prices are only known until the end of today or tomorrow. The app shows the known hourly prices, a forecast for the rest of the week with its uncertainty, and the cheapest time to charge an electric car or run household appliances. Prices include VAT, taxes and the local grid tariff.

SETUP AND MAIN FEATURES
No login or sample files are needed.
- On the first screen, type "Algade 1, 4500" and tap "Find", or choose any company in the "Netselskab" list, for example Cerius. Then tap "Kom i gang". The address lookup is an external service. If it does not answer, the app suggests the possible companies from the postal code.
- The front page shows the current price, a graph of the whole week and the cheapest time. Tap an hour in the graph for details, or pinch to zoom.
- Choose the number of hours and the deadline ("Færdig senest").
- Optional: tap the list icon at the bottom right, then the settings icon next to a place, and search for a car, for example "Tesla Model 3", or type a battery size, for example 75. The car list is bundled with the app and updated from GitHub Pages. The search runs on the device. The front page then shows a slider for the current and the wanted battery percentage. The app does not connect to the car.
- Tap the place name to add or switch places.
- "Om prognosen" shows forecast accuracy, data sources, help and the privacy policy.
- Tap the bell at the bottom left to turn on local notifications: one before the cheapest charging time and one before high prices. They are scheduled on the device. Background App Refresh is only used to fetch new prices, so the notifications stay correct.
- Home Screen and Lock Screen widgets are included.
- iPad: same features in a two-column layout, in all orientations.
- Apple Watch: shows the price, the next 24 hours and the cheapest time for each day, plus watch face complications. Set up a place on the iPhone first. The places are then sent to the watch with WatchConnectivity, and the watch downloads the prices itself.

EXTERNAL SERVICES
- GitHub Pages: hosts the price and forecast file and the list of car batteries the app downloads.
- Green Power Denmark: finds the grid company, only if the user searches for an address.
- Apple MapKit: suggests addresses while the user types in the address field.
The forecast is calculated on GitHub by the developer's own statistical model, using data from Energinet, Open-Meteo, ECMWF, MET Norway, Energy-Charts, ENTSO-E, EDF and Instrat. The app uses no authentication, payment, advertising, analytics or generative AI services.

REGIONS
Intended for Denmark only. The app works the same everywhere, but the prices cover Denmark (areas DK1 and DK2).

REGULATED INDUSTRY AND THIRD-PARTY MATERIAL
The app only provides information. It does not sell electricity, control chargers or give financial advice. It uses publicly available data, and sources and licences are listed in the app under "Om prognosen".

IN-APP PURCHASE
None. The app is free, with no ads or subscriptions.

## Faste valg

- Sprog: dansk som primært sprog
- Kategori: Værktøjer (Utilities)
- Pris: gratis, kun Danmark
- Support: https://lyngdal-lab.github.io/Ladetid/hjaelp.html
- Privatlivspolitik: https://lyngdal-lab.github.io/Ladetid/privatliv.html
- Copyright: 2026 Rasmus Lyngdal-Christensen
