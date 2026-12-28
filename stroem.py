"""Gemmer time for time, hvad strømmen i Danmark kommer fra, og hvad der løber over grænserne. Bruges ikke i prognosen endnu.

Kilde: Energinet, datasættet GenerationProdTypeExchange. Energinet retter tallene bagefter, så her gemmes det første, der blev vist
(version = Initial). Så kan vi senere se, hvad man vidste på dagen. Kører to gange om dagen i kabler.yml.
  data/stroem/historik.csv.gz   januar 2024 til og med måneden før starten, hentet én gang (rettede tal)
  data/stroem/2026-12.csv       én fil pr. måned derefter. Kun nye timer bliver tilføjet
Alt er MWh pr. time, altså MW i snit. Udveksling: plus er strøm ind i området, minus er strøm ud. Tider er UTC.
"""
import gzip, time
from pathlib import Path
import pandas as pd, requests

OUT = Path(__file__).parent / "data/stroem"
URL = "https://api.energidataservice.dk/dataset/GenerationProdTypeExchange"
COLS = {"TimeUTC": "tid", "PriceArea": "omr", "Version": "version", "GrossCon": "forbrug", "OffshoreWindPower": "havvind",
        "OnshoreWindPower": "landvind", "SolarPower": "sol", "Biomass": "biomasse", "Biogas": "biogas", "Waste": "affald",
        "FossilGas": "gas", "FossilOil": "olie", "FossilHardCoal": "kul", "ExchangeGreatBelt": "storebaelt",
        "ExchangeGermany": "tyskland", "ExchangeSweden": "sverige", "ExchangeNorway": "norge",
        "ExchangeNetherlands": "holland", "ExchangeGreatBritain": "england"}


def ask(start, end):
    return requests.get(URL, timeout=300, params={"start": f"{start:%Y-%m-%dT%H:%M}", "end": f"{end:%Y-%m-%dT%H:%M}", "timezone": "UTC",
                                                  "limit": 0, "sort": "TimeUTC,PriceArea", "columns": ",".join(COLS)})


def fetch(start, end):
    # Energinet tillader kun få opslag i træk. Svaret 429 betyder: vent lidt
    for wait in (0, 90, 180):
        time.sleep(wait)
        r = ask(start, end)
        if r.status_code != 429:
            break
    r.raise_for_status()
    d = pd.DataFrame(r.json()["records"], columns=list(COLS)).rename(columns=COLS)
    numbers = list(COLS.values())[3:]
    d[numbers] = d[numbers].astype(float).round().astype("Int64")   # hele MW er nøjagtigt nok
    d["tid"] = d.tid.str[:16]
    return d.dropna(subset=["forbrug"])   # timen er ikke gjort op endnu


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    now = pd.Timestamp.now("UTC").tz_localize(None)
    month = now.normalize().replace(day=1)
    history = OUT / "historik.csv.gz"
    if not history.exists():
        d = fetch(pd.Timestamp("2024-01-01"), month)
        with gzip.GzipFile(history, "wb", mtime=0) as f:   # mtime=0: samme indhold giver samme fil
            f.write(d.to_csv(index=False).encode())
        print(len(d), "rækker historik fra", d.tid.iloc[0], "til", d.tid.iloc[-1])
    # Nogle dage tilbage, så en mislykket kørsel ikke giver huller. Første gang hele måneden
    first = not (OUT / f"{now:%Y-%m}.csv").exists()
    new = fetch(month if first else now.normalize() - pd.Timedelta(days=5), now)
    for name, d in new.groupby(new.tid.str[:7]):
        f = OUT / f"{name}.csv"
        if f.exists():
            seen = pd.read_csv(f, usecols=["tid", "omr"])
            d = d[~(d.tid + d.omr).isin(set(seen.tid + seen.omr))]
        elif name < f"{month:%Y-%m}":
            continue   # ligger i historikken
        d.to_csv(f, mode="a", header=not f.exists(), index=False)
        print(name, len(d), "nye rækker")
