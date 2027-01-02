# Ladetid

Et bud på elprisen i Danmark en uge frem og det billigste tidspunkt at lade elbilen. Gratis og uden reklamer.

- **iPhone:** https://apps.apple.com/dk/app/id6852688027
- **Android og computer:** https://lyngdal-lab.github.io/Ladetid/

## Hvad ligger her?

| Sted | Indhold |
|---|---|
| `docs/index.html` | Web-appen: udseende, tekster og kode. Koden begynder med en vejviser |
| `docs/data.json` | Den nyeste prognose. Bliver lavet om morgen og eftermiddag |
| `docs/privatliv.html`, `docs/hjaelp.html` | Privatlivspolitik og hjælp. App Store linker til dem |
| `docs/history*.json`, `docs/log.json` | Tidligere priser og prognoser |
| `data/` | Arkiv og sikkerhedskopier af de åbne data |
| `kabler.py`, `stroem.py` | Samler meldinger om udlandskabler og strømmens kilder |
| grenen `iphone` | iPhone-appen |

Selve prognosemodellen ligger ikke her. Filerne i `data/` og `.json`-filerne i `docs/` laves automatisk. Ret dem ikke i hånden.

## Data

Energinet (Energi Data Service), [Open-Meteo](https://open-meteo.com/), ECMWF via Open-Meteo og [dynamical.org](https://dynamical.org) (CC BY 4.0), [MET Norway](https://api.met.no) i reserve (CC BY 4.0, omregnet), EDF (Licence Ouverte), Instrat (CO₂) og [Energy-Charts.info](https://www.energy-charts.info) (CC BY 4.0). Meldinger om afbrudte udlandsforbindelser kommer fra [ENTSO-E Transparency Platform](https://transparency.entsoe.eu) (CC BY 4.0). Appen henter selv de nyeste priser hos [Elprisen lige nu.dk](https://www.elprisenligenu.dk), når de mangler. Netselskabet findes ud fra adressen hos Green Power Denmark ([elnet.dk](https://elnet.dk)). Reserven for netselskaber efter postnummer bygger på [danish-electricity-price](https://github.com/Dvinge/danish-electricity-price) (© 2026 Kasper Dvinge, MIT).

## Licens

Copyright (c) 2026 Rasmus Lyngdal-Christensen. Koden her må bruges, ændres og deles gratis til ikke-kommercielle formål efter [PolyForm Noncommercial 1.0.0](LICENSE). Deler du den videre, skal licensen og linjen "Required Notice" følge med. Vil du bruge den kommercielt, så skriv til ladetid@outlook.dk.

Data tilhører kilderne ovenfor og følger deres egne vilkår.
