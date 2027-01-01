// Hjælp og privatlivspolitik, som ligger i appen og kan læses uden net.
// De samme tekster står på docs/hjaelp.html og docs/privatliv.html, som App Store linker til. Ret begge steder.
let MAIL = "[ladetid@outlook.dk](mailto:ladetid@outlook.dk)"

let HELP = [
    ("Prisen passer ikke med min regning", "Tjek, at netselskabet er rigtigt, og skriv elselskabets tillæg ind under Steder. Abonnementer er ikke med i prisen pr. kWh. Din regning er den, der gælder."),
    ("Prognosen ramte forkert", "Det sker. Priserne for i dag og i morgen er rigtige priser, når elbørsen har offentliggjort dem omkring kl. 13. Resten af ugen er et bud. Under Om prognosen kan du se, hvor godt den har ramt."),
    ("Kan jeg vælge procent i stedet for timer?", "Ja. Find din bil under Steder, eller skriv batteriets størrelse ind. Så kommer der et batteri på forsiden, hvor du kan trække fra den procent, bilen har nu, til den, du vil have. Appen kan ikke se bilens batteri, så du skal selv sætte den."),
    ("Hvad betyder baggrundens farve?", "Den følger prisen lige nu: grøn under 1 kr, gråblå fra 1 til 2 kr, orange fra 2 til 3,40 kr og rød derover."),
    ("Min bil er ikke på listen, eller tallet er forkert", "Skriv selv batteriets størrelse i kWh, helst den brugbare del. Den står ofte i bilens manual eller på importørens hjemmeside. Skriv gerne til \(MAIL), så retter jeg listen. Nye modeller bliver tilføjet løbende, uden at du skal opdatere appen."),
    ("Hvad betyder farverne i grafen?", "De følger selve prisen med det hele: grøn ved 50 øre og derunder, gul omkring 1,40 kr, orange omkring 2,60 kr og rød fra 3,60 kr. Er hele ugen dyr, bliver der altså ikke noget grønt. Farverne på batteriet viser derimod, hvor fuldt det er."),
    ("Hvad betyder den gule trekant?", "Risiko for priser over 4 kr. Den kommer, når prognosen er mindst 3,40 kr, og der er udsigt til lidt vind i Danmark og Tyskland. Cirka hver anden advarsel holder stik, og den fanger omkring halvdelen af de meget dyre dage. Ingen trekant er altså ikke en garanti for, at prisen bliver lav."),
    ("Varslet kom ikke, eller det passede ikke", "Tryk på klokken nederst på forsiden, og se, om varslet er slået til. Telefonen henter selv nye priser i baggrunden, men iOS bestemmer hvornår. Åbn appen en gang imellem, og lad Opdater i baggrunden være slået til, så passer varslerne bedst."),
    ("Uret viser ikke mine steder", "Åbn Ladetid på telefonen, mens uret er i nærheden, og åbn derefter appen på uret. Steder, batteri, ladetimer og frist vælges på telefonen."),
    ("Widgetten viser det forkerte sted", "Tryk på stedets navn øverst i widgetten for at skifte til det næste. Vil du have en widget til hvert sted, så hold fingeren på den, tryk på Rediger widget, og vælg sted."),
    ("Appen viser gamle priser", "Træk ned på forsiden. Prognosen bliver lavet om morgenen og om eftermiddagen."),
    ("Kontakt", "Skriv til \(MAIL). Fortæl gerne, hvilken iPhone du har, og hvad du trykkede på."),
]

let PRIVACY = [
    ("Kort fortalt", "Appen samler ikke oplysninger om dig. Der er ingen konto, ingen reklamer og ingen statistik over, hvordan du bruger appen."),
    ("Det, der bliver på dine enheder", "Dine valg gemmes kun på dine egne enheder: navnet på dine steder, netselskab, din bil, dens ladeeffekt og batteri, antal timer, frist, elselskabets tillæg og dine varsler. Widgetten læser dem samme sted, og har du Apple Watch, sender telefonen dem til dit ur. Varslerne laver telefonen selv. Jeg kan ikke se dem. Du sletter dem ved at slette appen. Tager du sikkerhedskopi af din iPhone, kan valgene være med i kopien."),
    ("Det, andre kan se", "Når appen henter data, ser den server, den henter fra, din IP-adresse. Jeg har ikke adgang til IP-adresserne."),
    ("GitHub", "Leverer priserne og prognosen. GitHub gemmer besøgendes IP-adresser af sikkerhedshensyn. Læs [GitHubs privatlivspolitik](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)."),
    ("Green Power Denmark", "Finder dit netselskab, hvis du selv bruger adressesøgningen. Så sendes vej, husnummer og postnummer dertil. Adressen gemmes ikke i appen."),
    ("Apple", "Giver forslag til adresser, hvis du bruger adressesøgningen. Det, du skriver i feltet, sendes til Apples korttjeneste. Læs [Apples privatlivspolitik](https://www.apple.com/dk/legal/privacy/dk/)."),
    ("Test og fejl", "Bruger du en testudgave gennem Apples TestFlight, kan jeg se de oplysninger, Apple deler med udvikleren, for eksempel telefonmodel, antal åbninger, nedbrud og det, du selv skriver til mig. Har du slået deling af analysedata til på din iPhone, kan Apple vise mig nedbrud og brug, uden at jeg kan se, hvem du er."),
    ("Dine rettigheder", "Du har ret til indsigt i, rettelse af og sletning af personoplysninger om dig. Du kan klage til [Datatilsynet](https://www.datatilsynet.dk)."),
    ("Kontakt", "Dataansvarlig er Rasmus Lyngdal-Christensen. Skriv til \(MAIL). Din mail bruges kun til at svare dig, og du kan altid bede om at få den slettet."),
    ("Opdateret", "1. januar 2027"),
]
