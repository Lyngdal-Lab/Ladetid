# Ladetid

Forudsiger elprisen i Danmark en uge frem og finder det billigste tidspunkt at lade elbilen.
Appen: https://lyngdal-lab.github.io/Ladetid/

Den er gratis at køre: GitHub laver prognosen hver dag og viser appen. Der er ingen server og ingen nøgler til datakilderne.

## Sådan hænger det sammen

1. `.github/workflows/elpris.yml` starter `forecast.py` morgen og eftermiddag.
2. `forecast.py` henter data, træner modellen, sender beskeden og gemmer filerne i `docs/`.
3. `docs/index.html` er appen. Den læser filerne og lægger tarif, afgifter og moms på.

## Filerne

| Fil | Indhold |
|---|---|
| `forecast.py` | Data, model, usikkerhed og besked. Begynder med en ordliste |
| `docs/index.html` | Hele appen: udseende, tekster og kode. Koden begynder med en vejviser |
| `docs/data.json` | Den nyeste prognose. Priser er kr/kWh uden moms |
| `docs/history.json`, `docs/history_old.json` | Timepriser fra 2024 og frem og fra 2016-2023, øre inkl. moms |
| `docs/log.json` | Tidligere prognoser, så fejlen kan måles |
| `docs/model.json` | Det, den ugentlige læring er nået frem til |
| `docs/state.json` | Hvilken dag der sidst er sendt besked |
| `data/` | Sikkerhedskopier og arkiv: priser, vejr, vejrudsigter, gas, CO₂, atomkraft, magasiner, tariffer samt vind, sol og forbrug (`generation.csv.gz`) |

Filerne i `data/` og `.json`-filerne i `docs/` laves af kørslen. Ret dem ikke i hånden.

## Sådan ændrer du noget

| Du vil | Ret |
|---|---|
| Ændre antal timer, område eller netselskab i beskeden | `RECIPIENTS` i `forecast.py` |
| Sende besked til en mere | Lav en ny secret med vedkommendes ntfy-emne, tilføj en linje i `RECIPIENTS`, og tilføj secret under `env:` i `elpris.yml` |
| Ændre tidspunktet for beskeden | `NOTIFY_HOUR` i `forecast.py`, og læg kørslerne i `elpris.yml` før |
| Rette et netselskabs tarifkode | `GRIDS` i `forecast.py` |
| Tilføje et netselskab til adressesøgningen | `GRID_AREAS` i `docs/index.html` (netområdets nummer og selskabets nummer fra `GRIDS`) |
| Prøve en ny datakilde | Tilføj den i `main()` og `with_level()` og en linje i `GROUPS`. Den ugentlige læring bruger den kun, hvis den hjælper |
| Ændre grænserne for farver og advarsel | `WARN_PRICE`, `COLOR_LOW` og `COLOR_HIGH` i `docs/index.html` |
| Ændre farver i appen | De første linjer under `style` i `docs/index.html` |
| Rette en tekst i appen | Søg efter teksten i `docs/index.html` |

Direkte på GitHub: åbn filen, tryk på blyanten, ret, og tryk "Commit changes". Går noget galt, kan den gamle udgave findes under "History".

## Afprøv en ændring

- **Kun appen:** Actions → Elpris → Run workflow. Slå "Send notifikation" fra og "Opdater kun appen" til.
- **Også beskeden:** Kør den med "Send notifikation med det samme" slået til.
- **På egen computer:** `pip install "pandas<4" "scikit-learn<2" requests holidays`, og kør `MORNING=true python forecast.py`. Se appen med `python -m http.server -d docs`.

Fejler en kørsel, kommer der en besked på telefonen, og årsagen står i loggen under Actions.

## Hemmeligheder

Emnet til ntfy ligger i repository-secret `NTFY_TOPIC`. Alle, der kender emnet, kan læse og sende beskeder, så skriv det aldrig i koden.

## Data

Energinet (Energi Data Service), Open-Meteo (bl.a. med vejrmodeller fra ECMWF og NOAA), EDF (Licence Ouverte), NVE, Instrat (CO₂) og [Energy-Charts.info](https://www.energy-charts.info) (CC BY 4.0). Appen henter selv de nyeste priser hos [Elprisen lige nu.dk](https://www.elprisenligenu.dk), når de mangler. Netselskabet findes ud fra adressen hos Green Power Denmark ([elnet.dk](https://elnet.dk)).
