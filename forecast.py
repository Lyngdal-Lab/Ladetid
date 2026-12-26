"""Ladetid: forudsiger elprisen en uge frem og sender en daglig ladeanbefaling.

Filen køres af GitHub (.github/workflows/elpris.yml) og gør dette, se main() nederst:

  1. Henter priser, vejr, brændselspriser, atomkraft og tariffer
  2. Regner vejret om til strøm (add_generation) og laver data om til tal, modellen kan lære af (features, with_level)
  3. Træner to modeller og blander deres bud (fit, lear, combine)
  4. Retter buddet med de seneste fejl og måler usikkerheden (forecast_area)
  5. Sender beskeden (advice, notify) og gemmer filerne, som appen viser (docs/)

Ord, der går igen:

  lead        antal dage efter den sidste dag med kendte priser (1 = første dag i prognosen)
  ref         den sidste dag med kendte priser. Måldagen er ref + lead
  level       gennemsnitsprisen de 7 dage til og med ref. Modellen forudsiger afvigelsen fra level
  spot        ren spotpris i kr/kWh uden moms. Alt i denne fil er uden moms, indtil der ganges med 1.25
  bp, raw     modellens bedste bud. lo/hi er den lave og høje ende af usikkerheden
  issue       den dag, en prognose blev lavet
  cfg         de datakilder og indstillinger, der er valgt i den ugentlige læring

Tidspunkter er i UTC. Døgn og klokkeslæt er i dansk tid, og et døgn kan derfor have 23, 24 eller 25 timer.
"""
import io, json, os, time
from datetime import timedelta
from pathlib import Path
import holidays, numpy as np, pandas as pd, requests
from joblib import Parallel, delayed
from sklearn.linear_model import LassoLarsIC
from sklearn.preprocessing import RobustScaler
from sklearn.ensemble import HistGradientBoostingRegressor as HGB

# ==================== Indstillinger, du kan ændre ====================
AREAS = ["DK1", "DK2"]
# Hvem får notifikation: navnet på den secret, der holder ntfy-emnet, prisområde, netselskab og timer i træk
RECIPIENTS = [{"secret": "NTFY_TOPIC", "area": "DK1", "grid": "5790000610099", "hours": 4}]
NOTIFY_HOUR = 16            # dansk tid. Kørslerne i elpris.yml skal ligge før
HISTORY_START = "2024-01-01"   # modellen lærer af data herfra
MIN_SAVING = 0.10           # kr/kWh, før det kan betale sig at vente
TUNE_EVERY = 7              # modellen afprøver kilder og indstillinger hver uge (se tidsplanen i elpris.yml)
LOG_DAYS = 90               # så mange dages prognoser gemmes i docs/log.json til at måle fejlen
# Lidt vind i Danmark og Tyskland. Appen advarer om priser over 4 kr, når prognosen samtidig er mindst 3,40 kr alt inkl.
# På et års test blev 45-58 % af de advarede døgn over 4 kr, og reglen fangede 40-53 % af de døgn, der blev det.
RISK_WIND = .35
# Nyt netselskab eller ny kode: slå op i "DatahubPricelist" på energidataservice.dk. Står der "Tarif mangler" i loggen,
# har selskabet skiftet kode.
# Netselskaber: GLN -> (visningsnavn, kode for Nettarif C). Alle bruger tidsinddelingen 0-6, 17-21 og resten.
GRIDS = {
    "5790000705184": ("Cerius", "30TR_C_ET"), "5790000610099": ("Dinel", "TCL<100_02"),
    "5790000836239": ("Elektrus", "6000091"), "5790001100520": ("Elnet Midt", "T3001"),
    "5790000392551": ("FLOW Elnet", "FE1 NT-01"), "5790001090166": ("Hammel Elforsyning", "C-Tarif"),
    "5790000610839": ("Hurup Elværk", "HEV-NT-01T"), "5790000704842": ("Konstant (151)", "C_FBTNTR_B"),
    "5790000683345": ("Konstant (245)", "C_FBTNTR_B"), "5790001090111": ("L-Net", "3000"),
    "5790001089023": ("Midtfyns Elforsyning", "TNT15000"), "5790001089030": ("N1 (131)", "CD"),
    "5790000611003": ("N1 (344)", "T-C-F-T-TD"), "5790002502699": ("N1 (016)", "C-Tarif"),
    "5790000395620": ("NOE Net", "30030"), "5790000681358": ("Netselskabet Elværk", "5NCFF"),
    "5790000610877": ("Nord Energi Net", "TAC"), "5790000681327": ("RAH Net", "RAH-C"),
    "5790000705689": ("Radius", "DT_C_01"), "5790000836727": ("Ravdex", "NT-C"),
    "5790001095444": ("Sunds Net", "SEF-NT-05"), "5790000392261": ("TREFOR", "C"),
    "5790000706686": ("TREFOR Øst (Bornholm)", "46"), "5790000706419": ("Tarm Elværk", "TEV-NT-01T"),
    "5790001088217": ("Veksel", "NT-01"), "5790000610976": ("Vores Elnet", "TNT1009"),
    "5790001089375": ("Zeanet", "43110"),
    "5790001095451": ("Aal El-Net", "AAL-NT-05"),
    "5790001095277": ("Elinord", "43300"),
    "5790000681105": ("Grindsted Elnet", "GEV-NT-01"),
}
# Steder, vejret hentes for: (navn, bredde, længde). Navnene bruges i features(). Ændres listen, skal data/weather.csv.gz
# og arkivet i data/forecasts*.npz også hentes forfra.
POINTS = [("hornsrev", 55.5, 7.8), ("tyskebugt", 54.2, 6.5), ("nordsoe", 56.5, 6.5),
          ("jylland", 56.2, 9.2), ("nordtyskland", 53.5, 9.5), ("sydtyskland", 49.0, 11.0)]
# Ekstra vejrpunkter til kandidatkilderne
EXTRA_POINTS = [("doggerbanke", 54.7, 2.0), ("oestersoe", 55.0, 13.0), ("sydsverige", 57.0, 14.0),
                ("holland", 53.0, 5.0), ("sydnorge", 59.5, 7.5)]

# Jævnstrømskabler fra Vestdanmark: (navn i appen, normal kapacitet i MW). Bruges kun til teksten i appen, når et kabel
# mangler kapacitet. Forbindelserne til Tyskland og fra Sjælland til Sverige er luftledninger og vekselstrøm uden et fast loft.
CABLES = {"ExchangeNorway": ("Kablerne til Norge", 1632), "ExchangeSweden": ("Kablerne til Sverige", 715),
          "ExchangeNetherlands": ("Kablet til Holland", 700), "ExchangeGreatBritain": ("Kablet til England", 1456),
          "ExchangeGreatBelt": ("Storebæltskablet", 590)}

# ==================== Faste navne og adresser ====================
TZ = "Europe/Copenhagen"
DOCS = Path(__file__).parent / "docs"
DATA = Path(__file__).parent / "data"
UA = {"User-Agent": "Ladetid (privat elprisprognose, github.com/Lyngdal-Lab/Ladetid)"}
EDS = "https://api.energidataservice.dk/dataset/"
VARS = "wind_speed_100m,shortwave_radiation,temperature_2m"
# Det, beslutningstræerne altid får at vide. Se features() og with_level() for betydningen.
BASE = ["wind_sea", "wind_land", "wind_de", "sun_dk", "sun_de", "temp", "wind_day", "sun_day",
         "hour", "dow", "hol", "level", "level_h", "lead"]
# Kandidatkilder. Modellen bruger kun dem, der gør forudsigelsen bedre på data, den ikke har set.
# Ny kilde: tilføj kolonner i extra_features() og en linje her.
GROUPS = {
    "Forventet vind, sol og forbrug": ["gen_wind_de", "gen_sun_de", "gen_load_de", "gen_wind_dk", "gen_sun_dk", "gen_wind_nl",
                                       "gen_wind_se", "res", "res_day", "res_dev", "res_rel"],
    "Vind og sol i forhold til sidste uge": ["wind_rel", "sun_rel", "temp_rel"],
    "Vind i nabolandene": ["wind_uk", "wind_baltic", "wind_se", "wind_nl"],
    "Priser i nabolandene": ["lvl_DE", "lvl_NO2", "lvl_SE3", "lvl_SE4", "lvl_DK1", "lvl_DK2"],
    "Nedbør og temperatur i Norge": ["rain_no", "temp_no"],
    "Fransk atomkraft ude af drift": ["nuc_out", "nuc_delta"],
    "Vand i norske magasiner": ["hyd_no2", "hyd_no", "hyd_change"],
    "Gas- og CO2-priser": ["ccgt", "ccgt_d", "ccgt_rel"],
    "Prisens retning": ["trend", "spread"],
    "Årstid": ["doy_sin", "doy_cos"],
}
# Altid med. Den ugentlige læring træner på det rigtige vejr og kan ikke se hele gevinsten, som er målt på vejrudsigter.
ALWAYS = ["Forventet vind, sol og forbrug"]
# Indstillinger, den ugentlige læring prøver. leaves: hvor detaljerede træerne er. half_life: efter så mange dage tæller
# en gammel pris kun halvt (None = alle tæller lige meget).
PARAMS = {"leaves": [24, 12, 48], "half_life": [None, 365, 120]}
DEFAULT = {"groups": [], "leaves": 24, "half_life": None}


# ==================== 1. Hentning af data ====================
# Alle kilder er gratis og kræver ingen nøgle.
def get(url, params):
    """Henter JSON. Prøver fire gange med længere og længere pause, før den giver op."""
    for i in range(4):
        try:
            r = requests.get(url, params=params, timeout=120)
            r.raise_for_status()
            return r.json()
        except requests.RequestException:
            if i == 3:
                raise
            time.sleep(20 * (i + 1))


def stored(name, fetch):
    """Henter en tabel og gemmer en kopi i data/ en gang om ugen. Svarer kilden ikke, bruges den gemte kopi."""
    f = DATA / f"{name}.csv.gz"
    try:
        d = fetch()
        if not len(d):
            raise ValueError("tomt svar")
    except Exception as e:
        if not f.exists():
            raise
        print(f"{name}: kilden svarer ikke, bruger den gemte kopi:", repr(e)[:150])
        return pd.read_csv(f, dtype={"GLN_Number": str, "ChargeTypeCode": str})
    if not f.exists() or pd.Timestamp.now().day_of_week == 6:
        DATA.mkdir(exist_ok=True)
        d.to_csv(f, index=False)
    return d


def save_price_archive(prices):
    """Ugentlig kopi af elpriserne i alle områder siden 2024 (kr/kWh ekskl. moms). 2016-2023 ligger i sin egen, faste fil."""
    f = DATA / "prices.csv.gz"
    if not f.exists() or pd.Timestamp.now().day_of_week == 6:
        prices.round(5).to_csv(f)


def fetch_generation(update):
    """Strøm fra vind og sol samt forbrug time for time siden 2024, i GW (Energy-Charts, Fraunhofer ISE).

    data/generation.csv.gz bruges til daglig. De nyeste uger hentes kun ved den ugentlige læring, for kilden tillader
    ikke mange kald, og modellen i add_generation() ændrer sig næsten ikke fra dag til dag."""
    f = DATA / "generation.csv.gz"
    old = pd.read_csv(f, index_col=0)
    old.index = pd.to_datetime(old.index, utc=True)
    if not update:
        return old
    new = {}
    for land in ("de", "dk", "nl", "se"):
        # Begynder 10 dage før landets sidste tal: de seneste tal bliver ofte rettet, og nogle lande kommer sent
        start = old[f"wind_{land}"].last_valid_index() - pd.Timedelta(days=10)
        try:
            j = get("https://api.energy-charts.info/public_power", {
                "country": land, "start": str(start.date()),
                "end": str((pd.Timestamp.now("UTC") - pd.Timedelta(days=1)).date())})
            t = pd.to_datetime(j["unix_seconds"], unit="s", utc=True)
            p = {x["name"]: pd.Series(x["data"], t, dtype=float) / 1000 for x in j["production_types"]}
            new[f"wind_{land}"] = p["Wind onshore"] + (p["Wind offshore"].fillna(0) if "Wind offshore" in p else 0)
            if land in ("de", "dk"):
                new[f"sun_{land}"], new[f"load_{land}"] = p["Solar"], p["Load"]
        except Exception as e:
            print("Energy-Charts mangler for", land, repr(e)[:150])
        time.sleep(35)
    if new:
        d = pd.DataFrame(new).resample("1h").mean()
        old = d.combine_first(old)[old.columns]
        old.round(3).to_csv(f)
        print("Vind, sol og forbrug opdateret til", old.dropna().index[-1])
    return old


def fetch_prices():
    """Timepriser i kr/kWh for alle områder. Elspotprices dækker til og med september 2025, DayAheadPrices resten."""
    old = pd.DataFrame(get(EDS + "Elspotprices", {"start": HISTORY_START, "end": "2025-10-01", "limit": 0,
                       "columns": "HourUTC,PriceArea,SpotPriceDKK,SpotPriceEUR"})["records"])
    old["v"] = old.SpotPriceDKK.astype(float).fillna(old.SpotPriceEUR.astype(float) * 7.46)
    new = pd.DataFrame(get(EDS + "DayAheadPrices", {"start": "2025-10-01", "limit": 0,
                       "columns": "TimeUTC,PriceArea,DayAheadPriceDKK"})["records"]).dropna()
    d = pd.concat([old.rename(columns={"HourUTC": "t"})[["t", "PriceArea", "v"]],
                   new.rename(columns={"TimeUTC": "t", "DayAheadPriceDKK": "v"})])
    d["t"] = pd.to_datetime(d.t, utc=True).dt.floor("h")   # kvarter -> time
    d["v"] = d.v.astype(float) / 1000
    return d.groupby(["t", "PriceArea"]).v.mean().unstack()


def _weather(url, points, var, extra):
    """Vejr time for time fra Open-Meteo. Kolonnerne hedder sted_variabel, fx hornsrev_wind_speed_100m."""
    p = {"latitude": ",".join(str(x[1]) for x in points), "longitude": ",".join(str(x[2]) for x in points),
         "hourly": var, "wind_speed_unit": "ms", "timezone": "GMT", **extra}
    out = {}
    for (name, *_), loc in zip(points, get(url, p), strict=True):
        h = loc["hourly"]
        idx = pd.to_datetime(h["time"], utc=True)
        for v in var.split(","):
            out[f"{name}_{v}"] = pd.Series(h[v], idx, dtype=float)
    return pd.DataFrame(out)


def fetch_weather(now):
    """Historik fra data/weather.csv.gz plus de nyeste dage og 10 dages prognose.

    Kun de dage, der mangler i filen, hentes. Prognosen har forrang, hvor den og historikken dækker samme time."""
    hist, fc = "https://historical-forecast-api.open-meteo.com/v1/forecast", "https://api.open-meteo.com/v1/forecast"
    xvar, f = "wind_speed_100m,temperature_2m,precipitation", DATA / "weather.csv.gz"

    def both(url, extra):
        a = _weather(url, POINTS, VARS, extra)
        try:   # ekstrakilder må aldrig vælte den daglige prognose
            return a.join(_weather(url, EXTRA_POINTS, xvar, extra))
        except Exception as e:
            print("Ekstra vejrpunkter mangler:", e)
            return a
    old = None
    if f.exists():
        old = pd.read_csv(f, index_col=0)
        old.index = pd.to_datetime(old.index, utc=True)
    start = pd.Timestamp(HISTORY_START, tz="UTC") if old is None else old.index[-1].floor("D")
    end, parts = (now - pd.Timedelta(days=2)).floor("D"), []
    while start <= end:
        stop = min(start + pd.Timedelta(days=120), end)
        parts.append(both(hist, {"start_date": f"{start:%Y-%m-%d}", "end_date": f"{stop:%Y-%m-%d}"}))
        start = stop + pd.Timedelta(days=1)
        if start <= end:
            time.sleep(20)   # hensyn til Open-Meteos grænse pr. minut
    if parts:
        old = pd.concat(([old] if old is not None else []) + parts)
        old = old[~old.index.duplicated(keep="last")].sort_index()
        if not f.exists() or len(parts) > 1 or now.day_of_week == 6:
            DATA.mkdir(exist_ok=True)
            old.round(1).to_csv(f)
    new = both(fc, {"past_days": 3, "forecast_days": 10})
    return new.combine_first(old).interpolate(limit=3)


def archived_forecasts(now, update):
    """Vejrudsigter, som de så ud 1-7 dage før. Lærer modellen, hvor usikkert vejret er. Udvides en gang om ugen.

    Giver {k: vejr forudsagt k dage før}. forecasts.npz er det faste arkiv, og forecasts_new.npz er det, der er kommet til.
    For at spare plads gemmes hele tal: vind og temperatur ganget med 10, sol som den er, og -9999 for manglende."""
    parts = []
    for f in (DATA / "forecasts.npz", DATA / "forecasts_new.npz"):
        if f.exists():
            z = np.load(f)
            d = pd.DataFrame(z["v"].astype("float32"), pd.to_datetime(z["t"], unit="s", utc=True), z["c"]).replace(-9999, np.nan)
            parts.append(d / np.where(d.columns.str.contains("shortwave"), 1, 10).astype("float32"))
    end = (now - pd.Timedelta(days=2)).floor("D")
    start = parts[-1].index[-1].floor("D") + pd.Timedelta(days=1)
    if update and start <= end:
        try:
            new = []
            while start <= end:
                stop, out = min(start + pd.Timedelta(days=29), end), []
                for pts, var in ((POINTS, VARS), (EXTRA_POINTS, "wind_speed_100m,temperature_2m")):
                    names = ",".join(f"{v}_previous_day{k}" for v in var.split(",") for k in range(1, 8))
                    out.append(_weather("https://previous-runs-api.open-meteo.com/v1/forecast", pts, names,
                                        {"start_date": f"{start:%Y-%m-%d}", "end_date": f"{stop:%Y-%m-%d}"}))
                new.append(pd.concat(out, axis=1)[parts[0].columns])
                start = stop + pd.Timedelta(days=1)
            tail = pd.concat(parts[1:] + new)
            i = pd.DataFrame({c: (tail[c] * (1 if "shortwave" in c else 10)).round() for c in tail}).fillna(-9999).astype("int16")
            np.savez_compressed(DATA / "forecasts_new.npz", v=i.to_numpy(), c=np.array(i.columns, dtype="U"), t=i.index.as_unit("s").asi8)
            parts = [parts[0], tail]
        except Exception as e:
            print("Arkivet med vejrudsigter blev ikke udvidet:", repr(e))
    d = pd.concat(parts)
    return {k: d[[c for c in d if c.endswith(f"previous_day{k}")]].rename(columns=lambda c: c.replace(f"_previous_day{k}", ""))
            for k in range(1, 8)}


def fuel_table(days):
    """Hvad det omtrent koster at lave strøm på gas, kr/kWh. Kun priser, der var kendt dagen før prognosen.

    Et gasværk bruger ca. 2 MWh gas og udleder ca. 0,4 ton CO2 pr. MWh strøm. 7,46 er eurokursen."""
    g = stored("gas", lambda: pd.DataFrame(get(EDS + "GasDailyBalancingPrice", {
        "start": HISTORY_START, "limit": 0, "columns": "GasDay,EEXSpotIndexEUR_MWh"})["records"]))
    g = g.set_index(pd.to_datetime(g.GasDay)).sort_index().EEXSpotIndexEUR_MWh.astype(float)

    def co2():
        r = requests.get("https://energy-api.instrat.pl/api/prices/co2", headers=UA, timeout=60, params={
            "date_from": "01-01-2024T00:00:00Z", "date_to": f"{days[-1]:%d-%m-%Y}T00:00:00Z"})
        r.raise_for_status()
        return pd.DataFrame(r.json())
    c = stored("co2", co2)
    c = c.set_index(pd.to_datetime(c.date).dt.tz_localize(None).dt.normalize()).sort_index().price.astype(float).groupby(level=0).last()
    # Datoen for de nyeste tal, prognosen må kende (se shift nedenfor). Vises i appen, så gamle tal kan ses
    dates = {k: str(x.dropna()[:days[-1] - pd.Timedelta(days=2)].index[-1].date()) for k, x in (("gas_day", g), ("co2_day", c))}
    # CO2-prisen ændrer sig langsomt, og kilden holder af og til pause i flere uger. Så bruges det seneste tal op til 30 dage
    g, c = g.reindex(days).ffill(limit=7), c.reindex(days).ffill(limit=30)
    cost = (2 * g + .4 * c) * 7.46 / 1000
    # shift(2): dagen ref er i morgen, når prognosen laves, så det nyeste sikre tal er fra i går
    out = pd.DataFrame({"ccgt": cost, "ccgt_d": cost - cost.rolling(7, min_periods=3).mean(), "_gas": g, "_co2": c}).shift(2)
    return out, dates


def fetch_flows(now):
    """Målt strøm på kablerne til udlandet de seneste 14 døgn, snit pr. time i MW (Energinet). Eksport er negativ."""
    j = get(EDS + "ElectricityProdex5MinRealtime", {
        "start": str((now - pd.Timedelta(days=14)).date()), "limit": 0, "filter": '{"PriceArea":["DK1"]}',
        "columns": ",".join(["Minutes5UTC", *CABLES])})
    d = pd.DataFrame(j["records"])
    d["t"] = pd.to_datetime(d["Minutes5UTC"])
    # asfreq giver tomme timer, hvor målingen mangler, så et hul ikke ligner et kabel uden strøm
    return d.set_index("t")[list(CABLES)].astype(float).resample("1h").mean().asfreq("1h")


def wind_share(wx, today):
    """Hvor stor en del af Danmarks elforbrug vinden ventes at dække i dag og de næste seks dage, i procent.

    Tallene er dem, prognosen selv bruger (add_generation). normal er gennemsnittet for det seneste år."""
    d = wx[["gen_wind_dk", "gen_load_dk"]].groupby(pd.to_datetime(wx.index.tz_convert(TZ).date)).mean()
    share = d.gen_wind_dk / d.gen_load_dk * 100
    t = pd.Timestamp(today)
    return {"normal": int(round(share[t - pd.Timedelta(days=365):t - pd.Timedelta(days=1)].mean())),
            "days": [[str(k.date()), int(round(v))] for k, v in share[t:t + pd.Timedelta(days=6)].dropna().items()]}


def limited_cables(flows):
    """Kabler, der ser ud til at mangle kapacitet lige nu. Vises under "Hvad påvirker prisen lige nu?".

    Bruges ikke i prognosen: i et års test gjorde kablerne den ikke bedre.

    Et kabel med lidt strøm er ikke nødvendigvis i stykker, for der kan bare være lidt at handle med. Derfor skal
    strømmen have ramt det samme, lave loft i mindst 4 af 24 timer. Teksten bliver stående, til strømmen kommer over
    loftet igen. Prøvet mod ENTSO-E's meldinger om kablerne i 2026."""
    out = []
    for c, (name, normal) in CABLES.items():
        f = flows[c].abs().dropna()
        for end in range(len(f), 23, -1):          # baglæns: find det nyeste døgn med et loft
            day = f.iloc[end - 24:end]
            top = day.max()
            if top < .75 * normal and (day >= top * .97).sum() >= 4:
                break
        else:
            continue
        limit = max(top * 1.05, 20)
        if f.iloc[end:].max() > limit:             # der har været mere strøm siden, så kablet er i orden igen
            continue
        over = f.index[f > limit]                  # loftet begyndte timen efter, at der sidst var mere strøm
        since = over[-1] + pd.Timedelta(hours=1) if len(over) else None
        out.append({"name": name, "mw": int(round(top)), "normal": normal,
                    "since": str(since.tz_localize("UTC").tz_convert(TZ).date()) if since is not None else None})
    return out


def fetch_outages():
    """EDF's meldinger om atomkraft ude af drift, alle versioner med udgivelsestidspunkt."""
    f, cols = DATA / "nuclear.csv.gz", ["Status", "Identifiant", "Nom", "Filière", "Type", "Date de publication"]

    # De to filer fra EDF har forskelligt datoformat, og den daglige har en ekstra linje øverst (skip)
    def parse(raw, skip):
        try:
            t = raw.decode("utf-8")
        except UnicodeDecodeError:
            t = raw.decode("cp1252", "replace")
        d = pd.read_csv(io.StringIO(t.split("\n", 1)[1] if skip else t), sep=";", decimal=",", low_memory=False)
        d = d[d["Filière"].str.startswith("Nucl", na=False) & d["Puissance disponible (MW)"].notna()]
        dt = lambda c: pd.to_datetime(d[c], format="%Y-%m-%d %H:%M:%S" if skip else "%d/%m/%Y %H:%M", errors="coerce")
        o = pd.DataFrame({"id": d["Identifiant"], "ver": d["Numéro de version"].astype(int), "status": d["Status"],
                          "unit": d["Nom"], "start": dt("Date de début"),
                          "end": dt("Date de fin").fillna(pd.Timestamp("2099-01-01")),
                          "loss": d["Puissance maximale (MW)"].astype(float) - d["Puissance disponible (MW)"].astype(float),
                          "pub": dt("Date de publication")})
        return o[(o.end >= pd.Timestamp(HISTORY_START) - pd.Timedelta(days=20)) & (o.loss > 0)].dropna()
    if f.exists():
        old = pd.read_csv(f, parse_dates=["start", "end", "pub"])
    else:
        r = requests.get("https://opendata.edf.fr/data-fair/api/v1/datasets/historique-des-indisponibilites-des-moyens-"
                         "de-production-de-edf-sa-depuis-2015/raw", timeout=300, headers=UA)
        r.raise_for_status()
        old = parse(r.content, False)
    try:
        r = requests.get("https://www.edf.fr/doaat/export/light/csv", timeout=180, headers=UA)
        r.raise_for_status()
        old = pd.concat([old, parse(r.content, True)])
    except Exception as e:
        print("EDF svarer ikke i dag, bruger de gemte nedetider:", e)
    old["pub"], old["start"], old["end"] = (old[c].dt.floor("min") for c in ("pub", "start", "end"))
    old = old.drop_duplicates(["id", "ver", "unit", "start", "end", "loss"], keep="last").sort_values(["pub", "id", "ver"])
    if not f.exists() or pd.Timestamp.now().day_of_week == 6:   # filen fra EDF rækker tre måneder tilbage
        DATA.mkdir(exist_ok=True)
        old.to_csv(f, index=False)
    return old


def nuclear_table(out, refs):
    """GW fransk atomkraft ude af drift på hver måldag, set med det, der var meldt ud dagen før referencedagen."""
    rows = {}
    for ref in refs:
        issue = ref - pd.Timedelta(days=1)
        o = out[(out["pub"] <= issue + pd.Timedelta(hours=12)) & (out.end > issue - pd.Timedelta(days=7))]
        # Kun nyeste version af hver melding, og ikke de annullerede
        o = o[(o.ver == o.groupby("id").ver.transform("max")) & ~o.status.str.startswith("Annul")]
        r = []
        for k in range(-6, 10):
            noon = issue + pd.Timedelta(days=k, hours=12)
            r.append(o[(o.start <= noon) & (o.end > noon)].groupby("unit").loss.max().sum() / 1000)
        # nuc_base = snit for den seneste uge, nuc_0 til nuc_8 = 0-8 dage efter ref
        rows[ref] = [np.mean(r[:7])] + r[7:]
    return pd.DataFrame.from_dict(rows, orient="index", columns=["nuc_base"] + [f"nuc_{k}" for k in range(9)])


def hydro_table(days):
    """Magasinfyldning i Norge i forhold til normalen for ugen (NVE). Tallet for en søndag kommer onsdagen efter."""
    d = stored("norske_magasiner", lambda: pd.DataFrame(get(
        "https://biapi.nve.no/magasinstatistikk/api/Magasinstatistikk/HentOffentligData", {})))
    d["dato"] = pd.to_datetime(d.dato_Id)
    c = pd.DataFrame(index=days)
    for name, q in {"hyd_no2": (d.omrType == "EL") & (d.omrnr == 2), "hyd_no": d.omrType == "NO"}.items():
        s = d[q].set_index("dato").sort_index()
        normal = s[(s.iso_aar >= 2004) & (s.iso_aar < 2024)].groupby("iso_uke").fyllingsgrad.median()
        dev = s.fyllingsgrad - s.iso_uke.map(normal).ffill()
        # Tallet flyttes 4 dage frem til den dag, det blev kendt, og gælder til det næste kommer
        put = lambda x: x.set_axis(x.index + pd.Timedelta(days=4)).reindex(days, method="ffill", limit=21)
        c[name] = put(dev)
        if name == "hyd_no2":
            c["hyd_change"], c["_fill"] = put(dev.diff(4)), put(s.fyllingsgrad)
            day = str(s[:days[-1] - pd.Timedelta(days=4)].index[-1].date())   # søndagen, tallet gælder for
    return c, day


def tariffs(days):
    """Pr. dag: faste afgifter samt [lav, høj, spids] for hvert netselskab, kr/kWh ekskl. moms."""
    q = lambda gln, codes: pd.DataFrame(get(EDS + "DatahubPricelist", {"limit": 0, "filter": json.dumps(
        {"GLN_Number": gln, "ChargeTypeCode": codes, "ChargeType": ["D03"]})})["records"])
    allg = stored("nettariffer", lambda: q(list(GRIDS), sorted({c for _, c in GRIDS.values()})))
    state = stored("afgifter", lambda: q(["5790000432752"], ["40000", "41000", "EA-001"]))

    def valid(df, d):
        d = pd.Timestamp(d)
        end = pd.to_datetime(df.ValidTo).fillna(pd.Timestamp("2099-01-01"))
        ok = df[(pd.to_datetime(df.ValidFrom) <= d) & (end > d)].sort_values("ValidFrom")
        # Er næste periodes tarif ikke offentliggjort endnu, bruges den seneste kendte
        return ok if len(ok) else df[pd.to_datetime(df.ValidFrom) <= d].sort_values("ValidFrom")
    # Elafgift samt Energinets to tariffer (40000 og 41000), ens for alle netselskaber
    fees = {str(d): round(float(valid(state, d).groupby("ChargeTypeCode").Price1.last().astype(float).sum()), 4) for d in days}
    grids = {}
    for gln, (name, code) in GRIDS.items():
        g, t = allg[(allg.GLN_Number.astype(str) == gln) & (allg.ChargeTypeCode == code)], {}
        for d in days:
            v = valid(g, d)
            if not len(v):
                break
            p = pd.Series([v.iloc[-1][f"Price{i}"] for i in range(1, 25)], dtype=float).ffill()
            # 24 timepriser bliver til tre: laveste (nat), midterste (dag) og højeste (kl. 17-21)
            t[str(d)] = [round(float(x), 4) for x in (p.min(), p.median(), p.max())]
        if len(t) == len(days):
            grids[gln] = {"name": name, "days": t}
        else:
            print("Tarif mangler:", name)
    return fees, grids


def add_costs(spot, t, fees, grid):
    """Spotpris -> det, man betaler i stikkontakten: afgifter, nettarif og moms lagt til. Samme regnestykke som priceRows() i appen."""
    l = t.tz_convert(TZ)
    lo, mid, hi = grid["days"][str(l.date())]
    return (spot + fees[str(l.date())] + (lo if l.hour < 6 else hi if 17 <= l.hour < 21 else mid)) * 1.25


# ==================== 2. Data gjort klar til modellen ====================
def add_generation(wx, old_fc, gen):
    """Regner vejret om til strøm: hvor mange GW vind og sol ventes at give, og hvor stort forbruget bliver.

    Hvert tal får sin egen lille model, trænet på vejr og faktisk produktion siden 2024. Resultatet lægges i kolonnerne
    gen_* i vejrtabellerne, både det rigtige vejr og de arkiverede vejrudsigter, så features() kan bruge dem.
    Gjorde prognosen ca. 5 % bedre på et års test."""
    def inputs(w):
        l = w.index.tz_convert(TZ)
        x = w[[c for c in cols if c in w]].reindex(columns=cols)
        dk, de = holidays.country_holidays("DK"), holidays.country_holidays("DE")
        off = {d: int(d in dk or d in de or (d.month, d.day) in ((12, 24), (12, 31))) for d in set(l.date)}
        return x.assign(hour=l.hour, dow=l.day_of_week, hol=[off[d] for d in l.date], doy=l.day_of_year,
                        year=l.year + l.day_of_year / 365,   # udbygning af vind og sol
                        xmas=(((l.month == 12) & (l.day >= 23)) | ((l.month == 1) & (l.day <= 2))).astype(int))

    cols = [c for c in wx if "precip" not in c]
    tables = {0: wx, **old_fc}
    X, out = {k: inputs(w) for k, w in tables.items()}, {k: {} for k in tables}
    # Fem modeller laver hver deres del af fortiden (21 dage ad gangen), så ingen time forudsiges af en model, der har
    # set facit. Ellers ville tallene se for gode ud i træningen. Fremtiden forudsiges af en model trænet på det hele.
    part = lambda i: ((i - gen.index[0]).days // 21) % 5
    for name in gen:
        y = gen[name].dropna()
        y = y[y.index.isin(wx.index)]
        use = [c for c in X[0] if not name.startswith("load") or "wind" not in c]
        make = lambda: HGB(max_iter=300, learning_rate=.07, max_leaf_nodes=31, min_samples_leaf=60, l2_regularization=1.,
                           random_state=0)
        A, b = X[0].loc[y.index, use], part(y.index)
        full = make().fit(A, y)
        folds = [make().fit(A[b != j], y[b != j]) for j in range(5)]
        for k, x in X.items():
            p, past, j = full.predict(x[use]), x.index <= y.index[-1], part(x.index)
            for i, m in enumerate(folds):
                if (past & (j == i)).any():
                    p[past & (j == i)] = m.predict(x.loc[past & (j == i), use])
            out[k]["gen_" + name] = p
    joined = {k: w.join(pd.DataFrame(out[k], w.index)) for k, w in tables.items()}
    return joined.pop(0), joined


def features(wx, idx):
    """Vejr og kalender time for time.

    wind_*   vind omregnet til møllers ydelse, 0-1 (hav, land, Nordtyskland og nabolande)
    sun_*    solindstråling i W/m2, temp = snit af tre steder
    *_day    døgnets gennemsnit
    hol      1 på danske og tyske helligdage samt juleaften og nytårsaften
    doy_*    årstiden som en cirkel, så december og januar ligger ved siden af hinanden"""
    w = wx.reindex(idx)
    zero = pd.Series(np.nan, idx)
    # Forenklet effektkurve for en vindmølle: 0 under 3 m/s, fuld effekt ved 12, stop over 25
    def pc(n):
        v = w.get(f"{n}_wind_speed_100m", zero)
        return ((v.clip(3, 12) ** 3 - 27) / 1701).where(~(v >= 25), 0)
    loc = idx.tz_convert(TZ)
    f = pd.DataFrame(index=idx)
    f["wind_sea"] = (pc("hornsrev") + pc("tyskebugt") + pc("nordsoe")) / 3
    f["wind_land"], f["wind_de"] = pc("jylland"), pc("nordtyskland")
    f["sun_dk"] = w["jylland_shortwave_radiation"]
    f["sun_de"] = (w["nordtyskland_shortwave_radiation"] + w["sydtyskland_shortwave_radiation"]) / 2
    f["temp"] = (w["jylland_temperature_2m"] + w["nordtyskland_temperature_2m"] + w["sydtyskland_temperature_2m"]) / 3
    f["date"], f["hour"], f["dow"] = loc.date, loc.hour, loc.day_of_week
    f["wind_day"] = (f.wind_sea + f.wind_land + f.wind_de).groupby(f.date).transform("mean")
    f["sun_day"] = f.sun_de.groupby(f.date).transform("mean")
    dk, de = holidays.country_holidays("DK"), holidays.country_holidays("DE")
    f["wind_uk"], f["wind_baltic"], f["wind_se"], f["wind_nl"] = (
        pc("doggerbanke"), pc("oestersoe"), pc("sydsverige"), pc("holland"))
    f["temp_no"] = w.get("sydnorge_temperature_2m", zero)
    # Forventet strøm i GW fra add_generation(). res er det forbrug, som vind og sol ikke dækker, og som dyrere
    # kraftværker derfor skal levere. res_dev er timens afvigelse fra døgnets snit.
    for k in ("wind_de", "sun_de", "load_de", "wind_dk", "sun_dk", "load_dk", "wind_nl", "wind_se"):
        f["gen_" + k] = w.get("gen_" + k, zero)
    f["res"] = (f.gen_load_de + f.gen_load_dk - f.gen_wind_de - f.gen_sun_de - f.gen_wind_dk - f.gen_sun_dk
                - f.gen_wind_nl - f.gen_wind_se)
    f["res_day"] = f.res.groupby(f.date).transform("mean")
    f["res_dev"] = f.res - f.res_day
    doy = loc.day_of_year * 2 * np.pi / 365.25
    f["doy_sin"], f["doy_cos"] = np.sin(doy), np.cos(doy)
    f["hol"] = [int(d in dk or d in de or (d.month, d.day) in ((12, 24), (12, 31))) for d in f.date]
    return f


def levels(price, last_day):
    """Gennemsnit af de 7 dage til og med last_day: samlet og pr. time."""
    loc = price.index.tz_convert(TZ)
    t = price.groupby([loc.date, loc.hour]).mean().unstack()
    t.index = pd.to_datetime(t.index)
    t = t.reindex(pd.date_range(t.index[0], pd.Timestamp(last_day)))
    byh = t.rolling(7, min_periods=4).mean()
    return byh.mean(axis=1), byh


def daily_context(price, areas, wx, last_day, extra):
    """Hvad man vidste pr. dag: ugeniveauer for nabopriser, vejr og nedbør. Bruger kun data til og med dagen."""
    days = pd.date_range(pd.Timestamp(price.index[0].tz_convert(TZ).date()), pd.Timestamp(last_day))

    def daily(s):
        return s.groupby(pd.to_datetime(s.index.tz_convert(TZ).date)).mean().reindex(days)
    c = pd.DataFrame(index=days)
    p = daily(price)
    c["trend"] = p.rolling(3, min_periods=2).mean() - p.rolling(7, min_periods=4).mean()
    hi = price.groupby(pd.to_datetime(price.index.tz_convert(TZ).date)).agg(lambda x: x.max() - x.min()).reindex(days)
    c["spread"] = hi.rolling(7, min_periods=4).mean()
    for a in ("DE", "NO2", "SE3", "SE4", "DK1", "DK2"):
        c[f"lvl_{a}"] = daily(areas.get(a, price)).rolling(7, min_periods=4).mean()   # eget område giver 0 i forskel
    f = features(wx, wx.index)
    c["_wind"] = daily(f.wind_sea + f.wind_land + f.wind_de).rolling(7, min_periods=4).mean()
    c["_sun"], c["_temp"] = (daily(f[k]).rolling(7, min_periods=4).mean() for k in ("sun_de", "temp"))
    c["_res"] = daily(f.res).rolling(7, min_periods=4).mean()
    r = "sydnorge_precipitation"
    c["rain_no"] = daily(wx[r]).rolling(30, min_periods=10).mean() if r in wx else np.nan
    return c.join(extra)


def with_level(f, lead, lvl, byh, ctx):
    """Lægger det til, man vidste på dagen ref, når måldagen ligger lead dage senere.

    Det er her, der passes på, at modellen aldrig ser ind i fremtiden: alt slås op på ref og ikke på måldagen.
    level_h er timens normale afvigelse fra level, og *_rel er forskellen til den seneste uge."""
    f = f.copy()
    ref = pd.to_datetime(f.date) - pd.Timedelta(days=lead)
    f["lead"] = lead
    f["level"] = lvl.reindex(ref).values
    f["level_h"] = byh.stack().reindex(pd.MultiIndex.from_arrays([ref, f.hour])).values - f.level.values
    c = ctx.reindex(ref).set_index(f.index)
    for k in ("trend", "spread", "rain_no", "hyd_no2", "hyd_no", "hyd_change"):
        f[k] = c.get(k, np.nan)
    f["nuc_out"] = c.get(f"nuc_{lead}", np.nan)
    f["nuc_delta"] = f.nuc_out - c.get("nuc_base", np.nan)
    for k in GROUPS["Priser i nabolandene"]:
        f[k] = c[k] - f.level
    f["ccgt"], f["ccgt_d"] = c.get("ccgt", np.nan), c.get("ccgt_d", np.nan)
    f["ccgt_rel"] = f.ccgt - f.level
    f["wind_rel"], f["sun_rel"], f["temp_rel"] = f.wind_day - c._wind, f.sun_day - c._sun, f.temp - c._temp
    f["res_rel"] = f.res_day - c._res
    return f


def lear_inputs(f, price):
    """Tilføjer det, den lineære model skal bruge: døgnpriser den sidst kendte dag og dagen før samt ugedage."""
    f = f.copy()
    l = price.index.tz_convert(TZ)
    h = price.groupby([pd.to_datetime(l.date), l.hour]).mean().unstack().ffill(axis=1)
    ref = pd.to_datetime(f.date) - pd.to_timedelta(f.lead, unit="D")
    new = {f"h{c}_{k}": h[c].reindex(ref - pd.Timedelta(days=k)).values - f.level.values for k in (0, 1) for c in h}
    new |= {f"dow{k}": (f.dow == k).astype(float).values for k in range(7)}
    return pd.concat([f, pd.DataFrame(new, f.index)], axis=1)


# ==================== 3. De to modeller ====================
# Beslutningstræer (fit) er gode til sammenhænge, der ikke er lige linjer. LEAR (lear) er en lineær model og mere stabil.
# De laver forskellige fejl, så en blanding rammer bedre end hver for sig (combine).

# Det, LEAR må vælge imellem. h0_0..h23_0 er timepriserne på dagen ref, og h0_1..h23_1 er dagen før.
LEAR = (["wind_sea", "wind_land", "wind_de", "sun_dk", "sun_de", "temp", "wind_day", "sun_day", "wind_uk", "wind_baltic",
         "wind_se", "wind_nl", "wind_rel", "sun_rel", "temp_rel", "level", "level_h", "trend", "spread", "hol", "hyd_no2",
         "hyd_change", "nuc_out", "nuc_delta", "ccgt", "ccgt_d", "ccgt_rel"] + GROUPS["Priser i nabolandene"]
        + GROUPS["Forventet vind, sol og forbrug"]
        + [f"dow{k}" for k in range(7)] + [f"h{c}_{k}" for k in (0, 1) for c in range(24)])


def _lear_one(tr, te, cols):
    """Én lineær model (én time på døgnet, ét antal dage frem). Lasso sætter selv de ligegyldige data til 0.

    Prisen presses sammen med arcsinh før træningen, så enkelte pristoppe ikke styrer det hele, og foldes ud bagefter."""
    tr, ok = tr.dropna(subset=cols + ["price"]), te.dropna(subset=cols)
    if len(tr) < 150 or not len(ok):
        return pd.Series(dtype=float)
    sc, y = RobustScaler(), (tr.price - tr.level).to_numpy()
    med = np.median(y)
    mad = np.median(np.abs(y - med)) * 1.4826 + 1e-6
    A = np.clip(np.nan_to_num(sc.fit_transform(tr[cols])), -8, 8)
    B = np.clip(np.nan_to_num(sc.transform(ok[cols])), -8, 8)
    m = LassoLarsIC(criterion="aic", max_iter=2000).fit(A, np.arcsinh((y - med) / mad))
    return pd.Series(np.sinh(np.clip(m.predict(B), -6, 6)) * mad + med + ok.level.to_numpy(), ok.index)


def lear(tr, te):
    """LEAR: en lineær model pr. time på døgnet og antal dage frem."""
    cols = [c for c in LEAR if te[c].notna().all() and tr[c].notna().mean() > .5]
    jobs = [(g, te[(te.lead == k[0]) & (te.hour == k[1])], cols) for k, g in tr.groupby(["lead", "hour"])]
    out = Parallel(-1)(delayed(_lear_one)(*j) for j in jobs if len(j[1]))
    return pd.concat(out)


# Det, modellen uden ugeniveau får at vide: vejr, forventet strøm og ugedag, men ingen priser. Gaspris og årstid må ikke
# komme med: de afslører, at det er en dyr periode, og så gættede den 0,90 kr på dage, hvor lignende dage kostede 0,15.
FREE = ([c for c in BASE if c not in ("level", "level_h", "lead")] + GROUPS["Vind i nabolandene"]
        + [c for c in GROUPS["Forventet vind, sol og forbrug"] if c != "res_rel"])
STRETCH = 1.2            # spåede stigninger over ugens niveau ganges med dette
FREE_WEIGHT = .65        # så meget tæller modellen uden ugeniveau højst
FREE_BELOW = 7.5         # GW. Ved så lidt udækket forbrug tæller den halvt så meget, og den er ude ved ca. 15


def loosen(pred, tr, te):
    """Retter to vaner, som et års prognoser viste. Begge skyldes, at modellen holder for hårdt fast i ugens prisniveau.

    1. Når prisen er på vej op, er den for forsigtig: spåede stigninger af døgnets pris gøres 20 % større.
    2. Når vind og sol dækker næsten alt forbrug, bliver strømmen billig, uanset hvor dyr ugen har været. Så tæller en
       model med, der slet ikke kender ugens priser. Den er dårligere til hverdag og bruges derfor kun de dage.

    Tilsammen ca. 2,5 % bedre på et års test, og ca. 20 % bedre på blæsende dage i en dyr uge."""
    rise = pred.groupby([te.lead, te.date]).transform("mean") - te.level
    out = pred + (STRETCH - 1) * rise.clip(lower=0)
    cols = [c for c in FREE if c in te and te[c].notna().mean() > .8]
    if "res_day" not in cols:   # forventet vind, sol og forbrug mangler i dag
        return out
    age = (pd.to_datetime(tr.date).max() - pd.to_datetime(tr.date)).dt.days
    m = HGB(loss="absolute_error", max_iter=250, learning_rate=.06, max_leaf_nodes=24, min_samples_leaf=40,
            l2_regularization=1., random_state=0).fit(tr[cols], tr.price, sample_weight=.5 ** (age / 365))
    w = (FREE_WEIGHT / (1 + np.exp((te.res_day - FREE_BELOW) / 2.5))).fillna(0)
    return (1 - w) * out + w * m.predict(te[cols])


def combine(tr_mix, tr_real, te, cfg, quantiles):
    """2/3 beslutningstræer og 1/3 LEAR, rettet af loosen(). Vægtene er valgt på et års test. Mangler LEAR en time, bruges
    træerne alene."""
    q = [pd.Series(m.predict(te[feats(cfg)]) + te.level, te.index) for m in fit(tr_mix, cfg, quantiles)]
    try:
        q3 = lear(tr_real, te).reindex(te.index).fillna(q[0])
    except Exception as e:
        print("LEAR fejlede, bruger kun træerne:", repr(e))
        q3 = q[0]
    return loosen((2 * q[0] + q3) / 3, tr_real, te), q


# ==================== 4. Usikkerhed og de første timer ====================
# Hvor stor fejlen er 1-7 dage frem i forhold til 4 dage frem. Målt på et helt års test.
GROWTH = np.array([.207, .231, .246, .270, .293, .305, .308]) / .270


# Lige efter den sidst kendte pris er fejlen meget mindre. Begge lister begynder ved midnat efter den sidst kendte pris.
# FIRST: usikkerheden time for time i forhold til normalt. ANCHOR: hvor meget den sidst kendte pris vejer (1 = alt).
FIRST = np.array([.39, .39, .44, .49, .50, .55, .63, .71])
ANCHOR = np.array([.97, .93, .88, .82, .75, .70, .42, .22, .12, .10, .05])


def growth(f):
    """Glidende vækst i usikkerheden time for time gennem ugen."""
    g = np.interp(f.lead + (f.hour - 11.5) / 24, np.arange(1, 8), GROWTH)
    first = np.append(FIRST, np.full(24 - len(FIRST), 9.))[f.hour.astype(int)]
    return pd.Series(np.where(f.lead == 1, np.minimum(g, first), g), f.index)


def anchor(pred, f, price):
    """Holder de første timer fast i den sidst kendte pris plus det typiske udsving fra kl. 23 (median af 28 døgn)."""
    l = price.index.tz_convert(TZ)
    h = price.groupby([pd.to_datetime(l.date), l.hour]).mean().unstack()
    step = pd.DataFrame({c: (h[c].shift(-1) - h[23]).rolling(28, min_periods=10).median().shift(1) for c in range(len(ANCHOR))})
    ref = pd.to_datetime(f.date) - pd.to_timedelta(f.lead, unit="D")
    last = h[23].reindex(ref).values + step.stack().reindex(pd.MultiIndex.from_arrays([ref, f.hour])).values
    w = np.where(f.lead == 1, np.append(ANCHOR, np.zeros(24 - len(ANCHOR)))[f.hour.astype(int)], 0.)
    w = np.where(np.isnan(last), 0., w)
    return pred * (1 - w) + np.nan_to_num(last) * w


# ==================== Beslutningstræer og ugentlig læring ====================
def feats(cfg):
    """De kolonner, træerne får: de faste og dem fra de valgte datakilder."""
    return BASE + [c for g in cfg["groups"] for c in GROUPS[g]]


def fit(train, cfg, quantiles=(None, .1, .9), iters=250):
    """Træner træerne. None giver bedste bud, og .1/.9 giver den pris, som 10 % / 90 % af priserne ligger under."""
    y = train.price - train.level
    w = None
    if cfg["half_life"]:   # nyere data vejer tungest
        age = (pd.Timestamp(train.date.max()) - pd.to_datetime(train.date)).dt.days
        w = .5 ** (age / cfg["half_life"])
    ms = []
    for q in quantiles:
        kw = dict(loss="absolute_error") if q is None else dict(loss="quantile", quantile=q)
        ms.append(HGB(max_iter=iters, learning_rate=.06, max_leaf_nodes=cfg["leaves"], min_samples_leaf=80,
                      l2_regularization=1., random_state=0, **kw).fit(train[feats(cfg)], y, sample_weight=w))
    return ms


def cv(train, cfg, last_day, offsets=(0, 28, 56, 84, 182, 273), days=28):
    """Fejl (kr/kWh inkl. moms) på seks perioder a 28 dage fordelt over året. Hver gang trænes kun på det, der lå før perioden."""
    d, out = pd.to_datetime(train.date), []
    for off in offsets:
        hi = pd.Timestamp(last_day) - pd.Timedelta(days=off)
        lo = hi - pd.Timedelta(days=days)
        tr, te = train[d <= lo], train[(d > lo) & (d <= hi)]
        if d[d <= lo].nunique() < 90:
            break
        m = fit(tr, cfg, (None,), 150)[0]
        out.append(float((m.predict(te[feats(cfg)]) + te.level - te.price).abs().mean() * 1.25))
    return np.array(out)


def tune(train, last_day, old):
    """Afprøver kilder og indstillinger. En ændring beholdes kun, hvis den hjælper mindst 1 % og i de fleste perioder.

    Kravet på 1 % er der for ikke at jagte tilfældigheder. Resultatet gemmes i docs/model.json og vises i appen."""
    t = train[train.lead.isin([1, 4, 7])]
    usable = [g for g, c in GROUPS.items() if t[c].notna().mean().min() > .8]
    best = {**DEFAULT, **{k: old[k] for k in DEFAULT if k in old}}
    best["groups"] = [g for g in dict.fromkeys(ALWAYS + best["groups"]) if g in usable]
    err, tried = cv(t, best, last_day), []
    if not len(err):
        return {**best, "tried": []}

    def better(cfg, name):
        nonlocal best, err
        e = cv(t, cfg, last_day)
        ok = e.mean() < err.mean() * .99 and (e < err).mean() > .5
        tried.append({"name": name, "gain": round(float(1 - e.mean() / err.mean()) * 100, 1), "kept": bool(ok)})
        print(f"  {name}: {tried[-1]['gain']} % {'beholdt' if ok else 'ikke beholdt'}")
        if ok:
            best, err = cfg, e
        return ok
    for g in [x for x in best["groups"] if x not in ALWAYS]:     # hjælper de nuværende kilder stadig?
        cfg = {**best, "groups": [x for x in best["groups"] if x != g]}
        e = cv(t, cfg, last_day)
        if e.mean() <= err.mean():
            best, err = cfg, e
            tried.append({"name": g, "gain": 0.0, "kept": False})
            print(f"  {g}: hjælper ikke længere, fjernet")
    dropped = {x["name"] for x in tried}
    for g in usable:
        if g not in best["groups"] and g not in dropped:
            better({**best, "groups": best["groups"] + [g]}, g)
    for v in PARAMS["leaves"]:
        if v != best["leaves"]:
            better({**best, "leaves": v}, f"Modelstørrelse {v}")
    for v in PARAMS["half_life"]:
        if v != best["half_life"]:
            better({**best, "half_life": v}, f"Vægt på nye data: {v or 'ingen'}")
    return {**best, "tried": tried, "cv": round(float(err.mean()), 3)}


# ==================== Lær af egne fejl ====================
# docs/log.json gemmer hver udsendt prognose: {område: {dato lavet: {tid: [raw, naive, rlo, rhi, mid, lo, hi]}}}
#   raw = modellens eget bud, naive = simpelt ugegennemsnit, rlo/rhi = usikkerhed om raw,
#   mid/lo/hi = det, der blev vist i appen efter alle rettelser

def log_frame(log, price):
    """Tidligere udsendte prognoser sat over for de priser, der faktisk kom."""
    out = []
    for issue, vals in log.items():
        for t, v in vals.items():
            raw, naive, lo, hi, final = v[:5]
            ts = pd.Timestamp(int(t), unit="s", tz="UTC")
            if ts in price.index:
                out.append((issue, (ts.tz_convert(TZ).date() - pd.Timestamp(issue).date()).days,
                            price[ts], raw, naive, lo, hi, final))
    return pd.DataFrame(out, columns=["issue", "lead", "y", "raw", "naive", "lo", "hi", "final"])


# "Efterklang" i appen: fejlen hænger ved fra dag til dag (korrelation ca. 0,5). Så meget af den føres videre 1-7 dage frem.
CARRY = np.array([1, .5, .25, .12, .06, .03, 0])


def recent_errors(log, price):
    """Døgnfejl (rigtig pris minus modellens eget bud, kr/kWh ekskl. moms) for den sidste prognose før hvert døgn."""
    out = {}
    if not log:
        return pd.Series(dtype=float, index=pd.DatetimeIndex([]))
    l = price.index.tz_convert(TZ)
    recent = price[l.date >= pd.Timestamp(min(log)).date()]
    for d, act in recent.groupby(recent.index.tz_convert(TZ).date):
        keys = [str(int(t.timestamp())) for t in act.index]
        issue = max((i for i, v in log.items() if all(k in v for k in keys)), default=None)
        if issue is not None and len(act) >= 23:
            out[pd.Timestamp(d)] = float(np.mean(act.to_numpy() - np.array([log[issue][k][0] for k in keys])))
    return pd.Series(list(out.values()), pd.DatetimeIndex(list(out)), dtype=float).sort_index()


def carry_over(err, last_day, lead):
    """Rettelse ud fra det seneste døgns fejl og de seneste 14 døgns skævhed. Begrænset, så ét chok ikke tager over."""
    last_day = pd.Timestamp(last_day)
    one = np.clip(err.get(last_day, 0.), -.2, .2)
    two = err[(err.index > last_day - pd.Timedelta(days=14)) & (err.index <= last_day)]
    bias = np.clip(two.mean(), -.1, .1) if len(two) >= 7 else 0.
    return pd.Series(.35 * CARRY[np.clip(lead.astype(int), 1, 7) - 1] * one + .3 * bias, lead.index)


def learn_from_errors(lf):
    """Lærer af egne fejl pr. antal dage frem: hvor meget modellen fortjener tillid i forhold til et simpelt
    ugegennemsnit, og hvor bredt usikkerhedsintervallet skal være. Små datamængder trækkes mod ingen ændring."""
    out = {}
    for lead, g in lf.groupby("lead"):
        n = g.issue.nunique()
        if n < 10:
            continue
        ws = np.linspace(0, 1, 21)
        w = ws[np.argmin([(g.y - (g.naive + x * (g.raw - g.naive))).abs().mean() for x in ws])]
        trust = n / (n + 20)
        w = 1 - trust * (1 - w)
        mid = g.naive + w * (g.raw - g.naive)
        half = np.where(g.y > mid, g.hi - g.raw, g.raw - g.lo).clip(.01)
        k = float(np.quantile((g.y - mid).abs() / half, .8))
        out[int(lead)] = (float(w), float(np.clip(1 + trust * (k - 1), .7, 5)))
    return out


def review(log, price, n=14):
    """Hvor godt ramte prognosen? For hvert døgn med kendte priser bruges den sidste prognose, før priserne kom."""
    l = price.index.tz_convert(TZ)
    by_day, out = {d: g for d, g in price[l.date >= pd.Timestamp(min(log, default="2099-01-01")).date()].groupby(
        lambda t: t.tz_convert(TZ).date())}, []
    for d, act in sorted(by_day.items()):
        keys = [str(int(t.timestamp())) for t in act.index]
        issue = max((i for i, v in log.items() if all(k in v for k in keys)), default=None)
        if issue is None or len(act) < 23:
            continue
        v = np.array([[log[issue][k][4], *(log[issue][k][5:7] or log[issue][k][2:4])] for k in keys], dtype=float)
        a = act.to_numpy()
        out.append({"d": str(d), "issue": issue, "mae": round(float(np.abs(v[:, 0] - a).mean() * 1.25), 3),
                    "bias": round(float((v[:, 0] - a).mean() * 1.25), 3), "n": len(a),
                    "hit": int(((a >= v[:, 1] - .005) & (a <= v[:, 2] + .005)).sum()),
                    "rows": [[int(k), *(round(float(x), 3) for x in r), round(float(y), 3)] for k, r, y in zip(keys, v, a)]})
    for r in out[:-1]:
        del r["rows"]       # kun det nyeste døgn vises time for time
    return out[-n:]


def live_accuracy(lf):
    """Gennemsnitlig fejl for de udsendte prognoser pr. antal dage frem, kr/kWh inkl. moms. Vises i appen."""
    return {str(int(k)): {"mae": round(float((g.y - g.final).abs().mean() * 1.25), 3),
                          "naiv": round(float((g.y - g.naive).abs().mean() * 1.25), 3), "n": int(g.issue.nunique())}
            for k, g in lf.groupby("lead")}


# ==================== 5. Beskeden på telefonen ====================
def best_windows(rows, n):
    """Alle sammenhængende vinduer på n timer."""
    out = []
    for i in range(len(rows) - n + 1):
        w = rows[i:i + n]
        out.append({"start": w[0]["t"], "end": w[-1]["t"] + timedelta(hours=1), "known": all(r["known"] for r in w),
                    "price": float(np.mean([r["p"] for r in w])), "hi": float(np.mean([r["hi"] for r in w])),
                    "lo": float(np.mean([r["lo"] for r in w]))})
    return out


def label(w, today):
    """Tidspunktet som tekst, fx "i morgen kl. 02–06" eller "lør 26/12 kl. 03–07"."""
    s, e = w["start"].tz_convert(TZ), w["end"].tz_convert(TZ)
    d = (s.date() - today).days
    day = {0: "i dag", 1: "i morgen"}.get(d) or f"{['man','tir','ons','tor','fre','lør','søn'][s.day_of_week]} {s.day}/{s.month}"
    return f"{day} kl. {s:%H}–{e:%H}"


kr = lambda x: f"{x:.2f}".replace(".", ",") + " kr"


def advice(rows, today, hours):
    """Titel og tekst til beskeden: den billigste kendte periode, og om det ser ud til at blive billigere senere.

    "Vent, hvis du kan" skrives kun, når selv den høje ende af prognosen er billigere end den kendte pris."""
    ws = best_windows(rows, hours)
    known = min((w for w in ws if w["known"]), key=lambda w: w["price"], default=None)
    later = min((w for w in ws if not w["known"]), key=lambda w: w["price"])
    if known is None:
        return f"Bedst: {label(later, today)}", f"Ca. {kr(later['price'])}/kWh. Kun prognose, for de kendte priser mangler."
    title = f"Lad {label(known, today)} · {kr(known['price'])}/kWh"
    rng = f"ca. {kr(later['price'])} ({kr(later['lo'])} til {kr(later['hi'])})"
    if later["price"] > known["price"] - MIN_SAVING:
        body = f"Ingen klart billigere periode i prognosen. Næstbedst: {label(later, today)}, {rng}."
    elif later["hi"] < known["price"]:
        far = (later["start"].tz_convert(TZ).date() - today).days > 3   # intervallet dækker ikke fejl i selve vejrudsigten
        body = f"Vent, hvis du kan: {label(later, today)}, {rng}." + (" Vejret kan nå at ændre sig." if far else "")
    else:
        body = f"Måske billigere senere: {label(later, today)}, {rng}. Usikkert."
    return title, body


def notify(secret, title, body, at=None):
    """Sender en besked med ntfy.sh. Med at planlægges den til det tidspunkt.

    secret er navnet på den hemmelighed på GitHub, der indeholder ntfy-emnet. Skriv aldrig selve emnet i koden."""
    topic = os.environ.get(secret, "").strip()
    if not topic:
        print(secret, "mangler, ingen notifikation sendt")
        return False
    msg = {"topic": topic, "title": title, "message": body, "tags": ["electric_plug"]}
    if at is not None:
        msg["delay"] = str(int(at.timestamp()))
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    if "/" in repo:
        o, r = repo.split("/")
        msg["click"] = f"https://{o.lower()}.github.io/{r}/"
    requests.post("https://ntfy.sh/", json=msg, timeout=30).raise_for_status()
    return True


# ==================== 6. Filer til appen og selve kørslen ====================
def history_json(p):
    """Timepriser til visningen Historik: spotpris inkl. moms i hele øre."""
    return json.dumps({"start": int(p.index[0].timestamp()), **{
        a: [None if pd.isna(v) else int(round(v * 125)) for v in p[a]] for a in AREAS}}, separators=(",", ":"))


def save_history(prices):
    """Gemmer docs/history.json (2024 og frem) og den ugentlige sikkerhedskopi af priserne."""
    p = prices[AREAS].dropna(how="all")
    p = p.reindex(pd.date_range(p.index[0], p.index[-1], freq="1h"))
    (DOCS / "history.json").write_text(history_json(p))
    save_price_archive(prices)


def forecast_area(area, prices, wx, old_fc, extra, cfg, log, now, today):
    """Prognose for ét prisområde: spotpris i kr/kWh ekskl. moms med usikkerhedsinterval."""
    print("==", area)
    price, areas = prices[area].dropna(), prices.drop(columns=area)
    last_known = price.index[-1]
    last_day = last_known.tz_convert(TZ).date()

    # --- Træningsdata: hver tidligere dag set fra 1-8 dage før, med det vejr, det faktisk blev ---
    lvl, byh = levels(price, last_day)
    ctx = daily_context(price, areas, wx[wx.index <= last_known], last_day, extra)
    f = features(wx, price.index)
    f["price"] = price
    train = pd.concat([with_level(f, L, lvl, byh, ctx) for L in range(1, 9)]).dropna(subset=BASE + ["price"])

    # Samme dage igen, men med vejret, som det var forudsagt på det tidspunkt. Prognosen laves dagen før ref,
    # så vejrudsigten er L + 1 dage gammel. Arkivet går højst 7 dage tilbage.
    real = pd.concat([with_level(features(old_fc[min(L + 1, 7)], price.index).assign(price=price), L, lvl, byh, ctx)
                      for L in range(1, 8)]).dropna(subset=BASE + ["price"])

    # Ugentlig selvforbedring
    age = (pd.Timestamp(today) - pd.Timestamp(cfg.get("tuned", "2000-01-01"))).days
    if os.environ.get("TUNE") == "true" or age >= 2 * TUNE_EVERY:   # normalt om natten; ellers som nødløsning
        print("Afprøver datakilder og indstillinger:")
        cfg = {**tune(train, last_day, cfg), "tuned": str(today)}
    cfg = {**DEFAULT, **cfg}
    cfg["groups"] = list(dict.fromkeys(ALWAYS + cfg["groups"]))

    # --- Timerne, der skal forudsiges: fra den sidst kendte pris og 7 dage efter i dag ---
    stop = (pd.Timestamp(today) + pd.Timedelta(days=8)).tz_localize(TZ).tz_convert("UTC")
    fut = pd.date_range(last_known + pd.Timedelta(hours=1), stop, freq="1h", inclusive="left")
    ff = features(wx, pd.date_range(now.floor("D"), stop, freq="1h", inclusive="left")).reindex(fut)
    lead = pd.to_datetime(ff.date).sub(pd.Timestamp(last_day)).dt.days
    X = pd.concat([with_level(ff[lead == L], L, lvl, byh, ctx) for L in sorted(lead.unique())])
    if X[["wind_sea", "sun_de", "temp"]].isna().any().any():
        raise SystemExit("Vejrprognosen dækker ikke hele ugen")
    # Mangler en kilde i dag, bruges den ikke i denne kørsel
    use = {**cfg, "groups": [g for g in cfg["groups"] if g in GROUPS and X[GROUPS[g]].notna().mean().min() > .8]}

    # --- Usikkerheden ---
    # Test på de seneste 28 dage i arkivet, som modellen ikke har set, med de vejrudsigter, der fandtes dengang.
    d, dr = pd.to_datetime(train.date), pd.to_datetime(real.date)
    cut = dr.max() - pd.Timedelta(days=28)
    leads = real.lead.isin([1, 4, 7])
    te = lear_inputs(real[(dr > cut) & leads], price).reset_index(drop=True)
    bp, (_, b10, b90) = combine(pd.concat([train[d <= cut], real[dr <= cut]]), lear_inputs(real[(dr <= cut) & leads], price),
                                te, use, (None, .1, .9))
    bp = anchor(bp, te, price)
    four = te.lead == 4
    bt = {"model": round(float((bp - te.price)[four].abs().mean() * 1.25), 3),
          "naiv": round(float((te.level + te.level_h - te.price)[four].abs().mean() * 1.25), 3)}
    # Usikkerheden måles: hvor langt over og under bedste bud lå de rigtige priser i testen? 10 % skal ligge under
    # intervallet og 10 % over. Modellens egen spredning giver forskellen mellem timerne, GROWTH væksten gennem ugen.
    # Spredningen glattes over 5 timer: hop fra time til time er tilfældige og gjorde ikke intervallet bedre i test.
    spread = lambda f, lo, hi: ((hi - lo) / 2).clip(lower=.03).groupby(f.lead.to_numpy()).transform(
        lambda x: x.rolling(5, center=True, min_periods=1).mean())
    typical = spread(te, b10, b90).groupby(te.lead).mean()
    # Mindst 70 % af den typiske længde: når modellen er mest sikker, ramte intervallet ellers kun 46 % af gangene.
    width = lambda f, lo, hi: (spread(f, lo, hi) / np.interp(f.lead, typical.index, typical)).clip(lower=.7) * growth(f)
    z = (te.price - bp) / width(te, b10, b90)
    k_lo, k_hi = max(.05, -float(z.quantile(.1))), max(.05, float(z.quantile(.9)))
    print("Usikkerhed:", round(k_lo, 2), "under og", round(k_hi, 2), "over")

    # --- Selve prognosen: træn på alt, og læg efterklang og anker på ---
    raw, (_, q10, q90) = combine(pd.concat([train, real]), lear_inputs(real, price), lear_inputs(X, price), use, (None, .1, .9))
    err = recent_errors(log, price)
    extra_fix = carry_over(err, last_day, X.lead)
    fixed = anchor(raw + extra_fix, X, price)   # ankeret har stadig det sidste ord de første timer
    raw = anchor(raw, X, price)
    print("Seneste døgnfejl:", err.tail(3).round(3).to_dict(), "| rettelse 1. dag:", round(float(extra_fix.iloc[0]), 3))
    rlo, rhi = raw - k_lo * width(X, q10, q90), raw + k_hi * width(X, q10, q90)
    naive = X.level + X.level_h
    # Når der er målt mindst 10 prognoser, justeres tilliden til modellen (w) og bredden (k) efter de rigtige fejl
    lf = log_frame(log, price)
    corr = learn_from_errors(lf)
    days_out = pd.Series([(t.date() - today).days for t in X.index.tz_convert(TZ)], X.index)
    w, k = (days_out.map(lambda L, i=i: corr.get(L, (1., 1.))[i]) for i in (0, 1))
    mid = naive + w * (raw - naive) + (fixed - raw)
    lo, hi = mid - k * (raw - rlo), mid + k * (rhi - raw)

    # --- Saml rækkerne til appen: kendt pris, hvor den findes, ellers prognosen ---
    risk = X.wind_day / 3 < RISK_WIND
    start = max(now.floor("h"), pd.Timestamp(today).tz_localize(TZ).tz_convert("UTC"))
    rows = []
    for t in pd.date_range(start, stop, freq="1h", inclusive="left"):
        v = [price[t]] * 3 if t in price.index else [mid[t], lo[t], hi[t]]
        rows.append({"t": t, "spot": v[0], "lo": v[1], "hi": v[2], "known": t in price.index,
                     "risk": bool(risk.get(t, False))})
    rev = review(log, price)
    print("Test:", bt, "| bruger:", use["groups"], use["leaves"], use["half_life"])
    log[str(today)] = {str(int(t.timestamp())): [round(float(z[t]), 3) for z in (raw, naive, rlo, rhi, mid, lo, hi)] for t in raw.index}
    info = {"backtest": bt, "accuracy": live_accuracy(lf), "review": rev,
            "learning": {"days": int(d.nunique()), "tuned": cfg.get("tuned"), "active": use["groups"],
                         "tried": cfg.get("tried", []), "corrected": sorted(corr),
                         "carry": round(float(extra_fix.iloc[0]) * 125, 1)}}
    return rows, info, cfg, dict(sorted(log.items())[-LOG_DAYS:])


def main():
    """Hele kørslen. Styres af tre miljøvariabler, som elpris.yml sætter:

    TEST     send beskeden med det samme (knappen "Run workflow")
    MORNING  opdater kun appen: ingen besked, og prognosen tæller ikke med i målingen
    TUNE     ugentlig læring: afprøv datakilder og indstillinger, gem docs/model.json, og stop

    En almindelig kørsel stopper, hvis beskeden er sendt i dag, eller hvis morgendagens priser mangler før kl. 15."""
    now = pd.Timestamp.now("UTC")
    local = now.tz_convert(TZ)
    today = local.date()
    test = os.environ.get("TEST") == "true"
    DOCS.mkdir(exist_ok=True)
    load = lambda n, d: json.loads((DOCS / n).read_text()) if (DOCS / n).exists() else d
    state, log, model = load("state.json", {}), load("log.json", {}), load("model.json", {})
    if log and "DK1" not in log:   # gammelt format fra før, der var to områder
        log = {"DK1": log}
    tuning = os.environ.get("TUNE") == "true"
    morning = os.environ.get("MORNING") == "true"   # opdaterer kun appen: ingen besked og ingen måling
    if state.get("notified") == str(today) and not (test or tuning or morning):
        print("Allerede sendt i dag")
        return
    prices = fetch_prices()
    last_day = prices[AREAS[0]].dropna().index[-1].tz_convert(TZ).date()
    if last_day <= today and local.hour < 15 and not (test or tuning or morning):
        print("Morgendagens priser er ikke klar, prøver igen ved næste kørsel")
        return
    wx = fetch_weather(now)
    days = pd.date_range(HISTORY_START, last_day)
    # Ekstra kilder. Svarer en af dem ikke, laves prognosen uden den. status vises under "Hvad påvirker prisen lige nu?"
    extra = pd.DataFrame(index=days)
    status = {}
    try:
        outages = fetch_outages()
        extra = extra.join(nuclear_table(outages, days))
        status["nuclear_out_gw"] = round(float(extra.nuc_1.iloc[-1]), 1)
        known = outages["pub"][outages["pub"] <= days[-1] - pd.Timedelta(hours=12)]   # samme skæring som i nuclear_table()
        status["nuclear_day"] = str(known.max().date())
    except Exception as e:
        print("Fransk atomkraft mangler i dag:", repr(e))
    try:
        hydro, status["hydro_day"] = hydro_table(days)
        extra = extra.join(hydro)
        status["hydro_no2"], status["hydro_no2_dev"] = (round(float(extra[c].iloc[-1]), 3) for c in ("_fill", "hyd_no2"))
    except Exception as e:
        print("Norske magasiner mangler i dag:", repr(e))
    try:
        fuel, dates = fuel_table(days)
        extra = extra.join(fuel.drop(columns=["_gas", "_co2"]))
        status["gas"], status["co2"] = round(float(fuel._gas.iloc[-1]), 1), round(float(fuel._co2.iloc[-1]), 1)
        status |= dates
    except Exception as e:
        print("Gas og CO2 mangler i dag:", repr(e))
    try:
        status["cables"] = limited_cables(fetch_flows(now))
    except Exception as e:
        print("Strømmen på udlandskablerne mangler i dag:", repr(e)[:300])
    print(status)
    old_fc = archived_forecasts(now, tuning)
    try:
        wx, old_fc = add_generation(wx, old_fc, fetch_generation(tuning))
        status["wind"] = wind_share(wx, today)
        print("Vindens andel af forbruget:", status["wind"])
    except Exception as e:
        print("Forventet vind, sol og forbrug mangler i dag:", repr(e)[:300])
    fees, grids = tariffs([today + timedelta(days=i) for i in range(9)])

    out, sent = {}, False
    for a in AREAS:
        rows, info, model[a], log[a] = forecast_area(a, prices, wx, old_fc, extra.drop(columns="_fill", errors="ignore"),
                                                     model.get(a, {}), log.get(a, {}), now, today)
        out[a] = {"rows": rows, **info}
    dump = lambda n, o: (DOCS / n).write_text(json.dumps(o, ensure_ascii=False, separators=(",", ":")))
    if tuning and not test:
        dump("model.json", {a: model[a] for a in AREAS})
        print("Læring gemt")
        return
    # Beskeden regnes fra kl. 16 og frem og planlægges til kl. 16, uanset hvornår kørslen bliver færdig
    at = pd.Timestamp(today).tz_localize(TZ).replace(hour=NOTIFY_HOUR)
    for r in [] if morning else RECIPIENTS:
        # En prognose viser aldrig under 0 kr (se priceRows() i appen). En kendt pris bruges, som den er
        rows = [{"t": x["t"], "known": x["known"],
                 **{n: max(add_costs(x[k], x["t"], fees, grids[r["grid"]]), -9 if x["known"] else 0)
                 for n, k in (("p", "spot"), ("lo", "lo"), ("hi", "hi"))}}
                for x in out[r["area"]]["rows"] if x["t"] >= max(at, now.ceil("h"))]
        title, body = advice(rows, today, r["hours"])
        rev = out[r["area"]]["review"][-1:]
        if rev and rev[0]["d"] == str(today + timedelta(days=1)):
            body += (f"\nPrognosen for i morgen ramte {kr(rev[0]['mae'])}/kWh ved siden af. "
                     f"{rev[0]['hit']} af {rev[0]['n']} timer lå inden for usikkerheden.")
        print(title, "\n" + body)
        sent |= notify(r["secret"], title, body, None if test or now > at - pd.Timedelta(seconds=30) else at)
    if sent and not test:
        state["notified"] = str(today)

    # Gem filerne til appen. En række er [tid i sekunder, spot, lav, høj, kendt pris, lidt vind]
    for a in out.values():
        a["rows"] = [[int(x["t"].timestamp()), round(float(x["spot"]), 4), round(float(x["lo"]), 4),
                      round(float(x["hi"]), 4), int(x["known"]), int(x["risk"])] for x in a["rows"]]
    model = {a: model[a] for a in AREAS}
    if not morning:
        dump("state.json", state)
        dump("log.json", log)
    dump("model.json", model)
    save_history(prices)
    dump("data.json", {"v": 2, "updated": now.isoformat(), "areas": out, "fees": fees, "grids": grids, "status": status})


if __name__ == "__main__":
    main()
