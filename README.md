# Ladetid
Forudsiger elprisen i DK1 en uge frem ud fra vejrdata og finder det billigste tidspunkt at lade elbilen


- `forecast.py` henter priser og vejr, træner modellen og sender notifikationen
- `docs/` er selve appen (GitHub Pages)
- `.github/workflows/elpris.yml` kører prognosen hver dag

Emnet til ntfy ligger i repository-secret `NTFY_TOPIC`. Data: Energinet (Energi Data Service), Open-Meteo, EDF (Licence Ouverte) og NVE. Appen henter selv de nyeste priser hos [Elprisen lige nu.dk](https://www.elprisenligenu.dk), når de mangler.
