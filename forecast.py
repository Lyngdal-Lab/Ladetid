"""Ugeprognose for elprisen + daglig ladeanbefaling (data: Energi Data Service, Open-Meteo)."""
import io, json, os, time
from datetime import timedelta
from pathlib import Path
import holidays, numpy as np, pandas as pd, requests
from sklearn.ensemble import HistGradientBoostingRegressor as HGB

# ---------- Indstillinger ----------
AREAS = ["DK1", "DK2"]
# Hvem får notifikation: navnet på den secret, der holder ntfy-emnet, prisområde, netselskab og timer i træk
RECIPIENTS = [{"secret": "NTFY_TOPIC", "area": "DK1", "grid": "5790000610099", "hours": 4}]
NOTIFY_HOUR = 16
HISTORY_START = "2024-01-01"
MIN_SAVING = 0.10           # kr/kWh, før det kan betale sig at vente
TUNE_EVERY = 7              # modellen afprøver kilder og indstillinger hver uge (se tidsplanen i elpris.yml)
LOG_DAYS = 90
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
}
# (navn, bredde, længde)
POINTS = [("hornsrev", 55.5, 7.8), ("tyskebugt", 54.2, 6.5), ("nordsoe", 56.5, 6.5),
          ("jylland", 56.2, 9.2), ("nordtyskland", 53.5, 9.5), ("sydtyskland", 49.0, 11.0)]
# Ekstra vejrpunkter til kandidatkilderne
EXTRA_POINTS = [("doggerbanke", 54.7, 2.0), ("oestersoe", 55.0, 13.0), ("sydsverige", 57.0, 14.0),
                ("holland", 53.0, 5.0), ("sydnorge", 59.5, 7.5)]
# -----------------------------------
TZ = "Europe/Copenhagen"
DOCS = Path(__file__).parent / "docs"
DATA = Path(__file__).parent / "data"
UA = {"User-Agent": "Ladetid (privat elprisprognose, github.com/Lyngdal-Lab/Ladetid)"}
EDS = "https://api.energidataservice.dk/dataset/"
VARS = "wind_speed_100m,shortwave_radiation,temperature_2m"
BASE = ["wind_sea", "wind_land", "wind_de", "sun_dk", "sun_de", "temp", "wind_day", "sun_day",
         "hour", "dow", "hol", "level", "level_h", "lead"]
# Kandidatkilder. Modellen bruger kun dem, der gør forudsigelsen bedre på data, den ikke har set.
# Ny kilde: tilføj kolonner i extra_features() og en linje her.
GROUPS = {
    "Vind og sol i forhold til sidste uge": ["wind_rel", "sun_rel", "temp_rel"],
    "Vind i nabolandene": ["wind_uk", "wind_baltic", "wind_se", "wind_nl"],
    "Priser i nabolandene": ["lvl_DE", "lvl_NO2", "lvl_SE3", "lvl_SE4", "lvl_DK1", "lvl_DK2"],
    "Nedbør og temperatur i Norge": ["rain_no", "temp_no"],
    "Fransk atomkraft ude af drift": ["nuc_out", "nuc_delta"],
    "Vand i norske magasiner": ["hyd_no2", "hyd_no", "hyd_change"],
    "Prisens retning": ["trend", "spread"],
    "Årstid": ["doy_sin", "doy_cos"],
}
PARAMS = {"leaves": [24, 12, 48], "half_life": [None, 365, 120]}
DEFAULT = {"groups": [], "leaves": 24, "half_life": None}


def get(url, params):
    for i in range(4):
        try:
            r = requests.get(url, params=params, timeout=120)
            r.raise_for_status()
            return r.json()
        except requests.RequestException:
            if i == 3:
                raise
            time.sleep(20 * (i + 1))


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
    """Historik fra data/weather.csv.gz plus de nyeste dage og 10 dages prognose."""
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


def fetch_outages():
    """EDF's meldinger om atomkraft ude af drift, alle versioner med udgivelsestidspunkt."""
    f, cols = DATA / "nuclear.csv.gz", ["Status", "Identifiant", "Nom", "Filière", "Type", "Date de publication"]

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
        o = o[(o.ver == o.groupby("id").ver.transform("max")) & ~o.status.str.startswith("Annul")]
        r = []
        for k in range(-6, 10):
            noon = issue + pd.Timedelta(days=k, hours=12)
            r.append(o[(o.start <= noon) & (o.end > noon)].groupby("unit").loss.max().sum() / 1000)
        rows[ref] = [np.mean(r[:7])] + r[7:]
    return pd.DataFrame.from_dict(rows, orient="index", columns=["nuc_base"] + [f"nuc_{k}" for k in range(9)])


def hydro_table(days):
    """Magasinfyldning i Norge i forhold til normalen for ugen (NVE). Tallet for en søndag kommer onsdagen efter."""
    d = pd.DataFrame(get("https://biapi.nve.no/magasinstatistikk/api/Magasinstatistikk/HentOffentligData", {}))
    d["dato"] = pd.to_datetime(d.dato_Id)
    c = pd.DataFrame(index=days)
    for name, q in {"hyd_no2": (d.omrType == "EL") & (d.omrnr == 2), "hyd_no": d.omrType == "NO"}.items():
        s = d[q].set_index("dato").sort_index()
        normal = s[(s.iso_aar >= 2004) & (s.iso_aar < 2024)].groupby("iso_uke").fyllingsgrad.median()
        dev = s.fyllingsgrad - s.iso_uke.map(normal).ffill()
        put = lambda x: x.set_axis(x.index + pd.Timedelta(days=4)).reindex(days, method="ffill", limit=21)
        c[name] = put(dev)
        if name == "hyd_no2":
            c["hyd_change"], c["_fill"] = put(dev.diff(4)), put(s.fyllingsgrad)
    return c


def tariffs(days):
    """Pr. dag: faste afgifter samt [lav, høj, spids] for hvert netselskab, kr/kWh ekskl. moms."""
    q = lambda gln, codes: pd.DataFrame(get(EDS + "DatahubPricelist", {"limit": 0, "filter": json.dumps(
        {"GLN_Number": gln, "ChargeTypeCode": codes, "ChargeType": ["D03"]})})["records"])
    allg = q(list(GRIDS), sorted({c for _, c in GRIDS.values()}))
    state = q(["5790000432752"], ["40000", "41000", "EA-001"])

    def valid(df, d):
        d = pd.Timestamp(d)
        end = pd.to_datetime(df.ValidTo).fillna(pd.Timestamp("2099-01-01"))
        ok = df[(pd.to_datetime(df.ValidFrom) <= d) & (end > d)].sort_values("ValidFrom")
        # Er næste periodes tarif ikke offentliggjort endnu, bruges den seneste kendte
        return ok if len(ok) else df[pd.to_datetime(df.ValidFrom) <= d].sort_values("ValidFrom")
    fees = {str(d): round(float(valid(state, d).groupby("ChargeTypeCode").Price1.last().astype(float).sum()), 4) for d in days}
    grids = {}
    for gln, (name, code) in GRIDS.items():
        g, t = allg[(allg.GLN_Number.astype(str) == gln) & (allg.ChargeTypeCode == code)], {}
        for d in days:
            v = valid(g, d)
            if not len(v):
                break
            p = pd.Series([v.iloc[-1][f"Price{i}"] for i in range(1, 25)], dtype=float).ffill()
            t[str(d)] = [round(float(x), 4) for x in (p.min(), p.median(), p.max())]
        if len(t) == len(days):
            grids[gln] = {"name": name, "days": t}
        else:
            print("Tarif mangler:", name)
    return fees, grids


def add_costs(spot, t, fees, grid):
    l = t.tz_convert(TZ)
    lo, mid, hi = grid["days"][str(l.date())]
    return (spot + fees[str(l.date())] + (lo if l.hour < 6 else hi if 17 <= l.hour < 21 else mid)) * 1.25


def features(wx, idx):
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
    r = "sydnorge_precipitation"
    c["rain_no"] = daily(wx[r]).rolling(30, min_periods=10).mean() if r in wx else np.nan
    return c.join(extra)


def with_level(f, lead, lvl, byh, ctx):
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
    f["wind_rel"], f["sun_rel"], f["temp_rel"] = f.wind_day - c._wind, f.sun_day - c._sun, f.temp - c._temp
    return f


def feats(cfg):
    return BASE + [c for g in cfg["groups"] for c in GROUPS[g]]


def fit(train, cfg, quantiles=(None, .1, .9), iters=250):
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
    """Afprøver kilder og indstillinger. En ændring beholdes kun, hvis den hjælper mindst 1 % og i de fleste perioder."""
    t = train[train.lead.isin([1, 4, 7])]
    usable = [g for g, c in GROUPS.items() if t[c].notna().mean().min() > .8]
    best = {**DEFAULT, **{k: old[k] for k in DEFAULT if k in old}}
    best["groups"] = [g for g in best["groups"] if g in usable]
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
    for g in list(best["groups"]):     # hjælper de nuværende kilder stadig?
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


def log_frame(log, price):
    """Tidligere udsendte prognoser sat over for de priser, der faktisk kom."""
    out = []
    for issue, vals in log.items():
        for t, (raw, naive, lo, hi, final) in vals.items():
            ts = pd.Timestamp(int(t), unit="s", tz="UTC")
            if ts in price.index:
                out.append((issue, (ts.tz_convert(TZ).date() - pd.Timestamp(issue).date()).days,
                            price[ts], raw, naive, lo, hi, final))
    return pd.DataFrame(out, columns=["issue", "lead", "y", "raw", "naive", "lo", "hi", "final"])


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


def live_accuracy(lf):
    return {str(int(k)): {"mae": round(float((g.y - g.final).abs().mean() * 1.25), 3),
                          "naiv": round(float((g.y - g.naive).abs().mean() * 1.25), 3), "n": int(g.issue.nunique())}
            for k, g in lf.groupby("lead")}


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
    s, e = w["start"].tz_convert(TZ), w["end"].tz_convert(TZ)
    d = (s.date() - today).days
    day = {0: "i dag", 1: "i morgen"}.get(d) or f"{['man','tir','ons','tor','fre','lør','søn'][s.day_of_week]} {s.day}/{s.month}"
    return f"{day} kl. {s:%H}–{e:%H}"


kr = lambda x: f"{x:.2f}".replace(".", ",") + " kr"


def advice(rows, today, hours):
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
    topic = os.environ.get(secret, "").strip()
    if not topic:
        print(secret, "mangler, ingen notifikation sendt"); return False
    msg = {"topic": topic, "title": title, "message": body, "tags": ["electric_plug"]}
    if at is not None:
        msg["delay"] = str(int(at.timestamp()))
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    if "/" in repo:
        o, r = repo.split("/"); msg["click"] = f"https://{o.lower()}.github.io/{r}/"
    requests.post("https://ntfy.sh/", json=msg, timeout=30).raise_for_status()
    return True


def forecast_area(area, prices, wx, extra, cfg, log, now, today):
    """Prognose for ét prisområde: spotpris i kr/kWh ekskl. moms med usikkerhedsinterval."""
    print("==", area)
    price, areas = prices[area].dropna(), prices.drop(columns=area)
    last_known = price.index[-1]
    last_day = last_known.tz_convert(TZ).date()
    lvl, byh = levels(price, last_day)
    ctx = daily_context(price, areas, wx[wx.index <= last_known], last_day, extra)
    f = features(wx, price.index); f["price"] = price
    train = pd.concat([with_level(f, L, lvl, byh, ctx) for L in range(1, 9)]).dropna(subset=BASE + ["price"])

    # Ugentlig selvforbedring
    age = (pd.Timestamp(today) - pd.Timestamp(cfg.get("tuned", "2000-01-01"))).days
    if os.environ.get("TUNE") == "true" or age >= 2 * TUNE_EVERY:   # normalt om natten; ellers som nødløsning
        print("Afprøver datakilder og indstillinger:")
        cfg = {**tune(train, last_day, cfg), "tuned": str(today)}
    cfg = {**DEFAULT, **cfg}

    stop = (pd.Timestamp(today) + pd.Timedelta(days=8)).tz_localize(TZ).tz_convert("UTC")
    fut = pd.date_range(last_known + pd.Timedelta(hours=1), stop, freq="1h", inclusive="left")
    ff = features(wx, pd.date_range(now.floor("D"), stop, freq="1h", inclusive="left")).reindex(fut)
    lead = pd.to_datetime(ff.date).sub(pd.Timestamp(last_day)).dt.days
    X = pd.concat([with_level(ff[lead == L], L, lvl, byh, ctx) for L in sorted(lead.unique())])
    if X[["wind_sea", "sun_de", "temp"]].isna().any().any():
        raise SystemExit("Vejrprognosen dækker ikke hele ugen")
    use = {**cfg, "groups": [g for g in cfg["groups"] if g in GROUPS and X[GROUPS[g]].notna().mean().min() > .8]}

    # Test på de seneste 28 dage, som modellen ikke har set. Vejret er her næsten perfekt, så tallet er optimistisk.
    d = pd.to_datetime(train.date); cut = pd.Timestamp(last_day) - pd.Timedelta(days=28)
    tr, te = train[d <= cut], train[(d > cut) & (train.lead == 4)]
    m = fit(tr, use, (None,))[0]
    bt = {"model": round(float((m.predict(te[feats(use)]) + te.level - te.price).abs().mean() * 1.25), 3),
          "naiv": round(float((te.level + te.level_h - te.price).abs().mean() * 1.25), 3)}

    q3 = np.column_stack([k.predict(X[feats(use)]) + X.level for k in fit(train, use, (.1, None, .9))])
    # De tre modeller trænes hver for sig og kan krydse hinanden. Sortering gør dem indbyrdes konsistente.
    rlo, raw, rhi = (pd.Series(c, X.index) for c in np.sort(q3, axis=1).T)
    naive = X.level + X.level_h
    lf = log_frame(log, price)
    corr = learn_from_errors(lf)
    days_out = pd.Series([(t.date() - today).days for t in X.index.tz_convert(TZ)], X.index)
    w, k = (days_out.map(lambda L, i=i: corr.get(L, (1., 1.))[i]) for i in (0, 1))
    mid = naive + w * (raw - naive)
    lo, hi = mid - k * (raw - rlo), mid + k * (rhi - raw)

    start = max(now.floor("h"), pd.Timestamp(today).tz_localize(TZ).tz_convert("UTC"))
    rows = []
    for t in pd.date_range(start, stop, freq="1h", inclusive="left"):
        v = [price[t]] * 3 if t in price.index else [mid[t], lo[t], hi[t]]
        rows.append({"t": t, "spot": v[0], "lo": v[1], "hi": v[2], "known": t in price.index})
    print("Test:", bt, "| bruger:", use["groups"], use["leaves"], use["half_life"])
    log[str(today)] = {str(int(t.timestamp())): [round(float(z[t]), 3) for z in (raw, naive, rlo, rhi, mid)] for t in raw.index}
    info = {"backtest": bt, "accuracy": live_accuracy(lf),
            "learning": {"days": int(d.nunique()), "tuned": cfg.get("tuned"), "active": use["groups"],
                         "tried": cfg.get("tried", []), "corrected": sorted(corr)}}
    return rows, info, cfg, dict(sorted(log.items())[-LOG_DAYS:])


def main():
    now = pd.Timestamp.now("UTC"); local = now.tz_convert(TZ); today = local.date()
    test = os.environ.get("TEST") == "true"
    DOCS.mkdir(exist_ok=True)
    load = lambda n, d: json.loads((DOCS / n).read_text()) if (DOCS / n).exists() else d
    state, log, model = load("state.json", {}), load("log.json", {}), load("model.json", {})
    if log and "DK1" not in log:
        log = {"DK1": log}
    tuning = os.environ.get("TUNE") == "true"
    morning = os.environ.get("MORNING") == "true"   # opdaterer kun appen: ingen besked og ingen måling
    if state.get("notified") == str(today) and not (test or tuning or morning):
        print("Allerede sendt i dag"); return
    prices = fetch_prices()
    last_day = prices[AREAS[0]].dropna().index[-1].tz_convert(TZ).date()
    if last_day <= today and local.hour < 15 and not (test or tuning or morning):
        print("Morgendagens priser er ikke klar, prøver igen ved næste kørsel"); return
    wx = fetch_weather(now)
    days = pd.date_range(HISTORY_START, last_day)
    extra = pd.DataFrame(index=days)
    status = {}
    try:
        extra = extra.join(nuclear_table(fetch_outages(), days))
        status["nuclear_out_gw"] = round(float(extra.nuc_1.iloc[-1]), 1)
    except Exception as e:
        print("Fransk atomkraft mangler i dag:", repr(e))
    try:
        extra = extra.join(hydro_table(days))
        status["hydro_no2"], status["hydro_no2_dev"] = (round(float(extra[c].iloc[-1]), 3) for c in ("_fill", "hyd_no2"))
    except Exception as e:
        print("Norske magasiner mangler i dag:", repr(e))
    print(status)
    fees, grids = tariffs([today + timedelta(days=i) for i in range(9)])

    out, sent = {}, False
    for a in AREAS:
        rows, info, model[a], log[a] = forecast_area(a, prices, wx, extra.drop(columns="_fill", errors="ignore"),
                                                     model.get(a, {}), log.get(a, {}), now, today)
        out[a] = {"rows": rows, **info}
    dump = lambda n, o: (DOCS / n).write_text(json.dumps(o, ensure_ascii=False, separators=(",", ":")))
    if tuning and not test:
        dump("model.json", {a: model[a] for a in AREAS})
        print("Læring gemt"); return
    at = pd.Timestamp(today).tz_localize(TZ).replace(hour=NOTIFY_HOUR)
    for r in [] if morning else RECIPIENTS:
        rows = [{"t": x["t"], "known": x["known"], **{n: add_costs(x[k], x["t"], fees, grids[r["grid"]])
                 for n, k in (("p", "spot"), ("lo", "lo"), ("hi", "hi"))}}
                for x in out[r["area"]]["rows"] if x["t"] >= max(at, now.ceil("h"))]
        title, body = advice(rows, today, r["hours"])
        print(title, "\n" + body)
        sent |= notify(r["secret"], title, body, None if test or now > at - pd.Timedelta(seconds=30) else at)
    if sent and not test:
        state["notified"] = str(today)

    for a in out.values():
        a["rows"] = [[int(x["t"].timestamp()), round(float(x["spot"]), 4), round(float(x["lo"]), 4),
                      round(float(x["hi"]), 4), int(x["known"])] for x in a["rows"]]
    model = {a: model[a] for a in AREAS}
    if not morning:
        dump("state.json", state); dump("log.json", log)
    dump("model.json", model)
    dump("data.json", {"v": 2, "updated": now.isoformat(), "areas": out, "fees": fees, "grids": grids, "status": status})


if __name__ == "__main__":
    main()
