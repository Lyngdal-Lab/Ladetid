"""Ugeprognose for elprisen + daglig ladeanbefaling (data: Energi Data Service, Open-Meteo)."""
import json, os, time
from datetime import timedelta
from pathlib import Path
import holidays, numpy as np, pandas as pd, requests
from sklearn.ensemble import HistGradientBoostingRegressor as HGB

# ---------- Indstillinger ----------
AREA = "DK1"
CHARGE_HOURS = 4            # timer i træk: ca. 44 kWh ved 11 kW, dvs. omkring 20-85 % på et 60 kWh batteri
GRID_GLN, GRID_CODE = "5790000610099", "TCL<100_02"   # Dinel, Nettarif C time
SUPPLIER_FEE = 0.0          # elselskabets tillæg, kr/kWh ekskl. moms
NOTIFY_HOUR = 16
HISTORY_START = "2025-10-01"
MIN_SAVING = 0.10           # kr/kWh, før det kan betale sig at vente
TUNE_EVERY = 7              # dage mellem hver gang modellen afprøver kilder og indstillinger
LOG_DAYS = 90
# (navn, bredde, længde)
POINTS = [("hornsrev", 55.5, 7.8), ("tyskebugt", 54.2, 6.5), ("nordsoe", 56.5, 6.5),
          ("jylland", 56.2, 9.2), ("nordtyskland", 53.5, 9.5), ("sydtyskland", 49.0, 11.0)]
# Ekstra vejrpunkter til kandidatkilderne
EXTRA_POINTS = [("doggerbanke", 54.7, 2.0), ("oestersoe", 55.0, 13.0), ("sydsverige", 57.0, 14.0),
                ("holland", 53.0, 5.0), ("sydnorge", 59.5, 7.5)]
# -----------------------------------
TZ = "Europe/Copenhagen"
DOCS = Path(__file__).parent / "docs"
EDS = "https://api.energidataservice.dk/dataset/"
VARS = "wind_speed_100m,shortwave_radiation,temperature_2m"
BASE = ["wind_sea", "wind_land", "wind_de", "sun_dk", "sun_de", "temp", "wind_day", "sun_day",
         "hour", "dow", "hol", "level", "level_h", "lead"]
# Kandidatkilder. Modellen bruger kun dem, der gør forudsigelsen bedre på data, den ikke har set.
# Ny kilde: tilføj kolonner i extra_features() og en linje her.
GROUPS = {
    "Vind og sol i forhold til sidste uge": ["wind_rel", "sun_rel", "temp_rel"],
    "Vind i nabolandene": ["wind_uk", "wind_baltic", "wind_se", "wind_nl"],
    "Priser i nabolandene": ["lvl_DE", "lvl_NO2", "lvl_SE3", "lvl_SE4"],
    "Nedbør og temperatur i Norge": ["rain_no", "temp_no"],
    "Prisens retning": ["trend", "spread"],
    "Årstid": ["doy_sin", "doy_cos"],
}
PARAMS = {"leaves": [24, 12, 48], "half_life": [None, 180, 60]}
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
    rec = get(EDS + "DayAheadPrices", {"start": HISTORY_START, "limit": 0,
              "columns": "TimeUTC,PriceArea,DayAheadPriceDKK"})["records"]
    d = pd.DataFrame(rec).dropna()
    d["t"] = pd.to_datetime(d.TimeUTC, utc=True).dt.floor("h")   # kvarter -> time
    w = (d.assign(v=d.DayAheadPriceDKK.astype(float) / 1000).groupby(["t", "PriceArea"]).v.mean().unstack())
    return w[AREA].dropna(), w.drop(columns=AREA)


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


def fetch_weather(now, points=POINTS, var=VARS):
    end = (now - timedelta(days=2)).strftime("%Y-%m-%d")
    old = _weather("https://historical-forecast-api.open-meteo.com/v1/forecast", points, var,
                   {"start_date": HISTORY_START, "end_date": end})
    new = _weather("https://api.open-meteo.com/v1/forecast", points, var, {"past_days": 3, "forecast_days": 10})
    return new.combine_first(old).interpolate(limit=3)


def tariffs(days):
    """Kr/kWh ekskl. moms pr. (dato, time): nettarif + Energinet + elafgift."""
    q = lambda gln, codes: pd.DataFrame(get(EDS + "DatahubPricelist", {"limit": 0, "filter": json.dumps(
        {"GLN_Number": [gln], "ChargeTypeCode": codes, "ChargeType": ["D03"]})})["records"])
    grid, state = q(GRID_GLN, [GRID_CODE]), q("5790000432752", ["40000", "41000", "EA-001"])

    def valid(df, d):
        d = pd.Timestamp(d)
        end = pd.to_datetime(df.ValidTo).fillna(pd.Timestamp("2099-01-01"))
        ok = df[(pd.to_datetime(df.ValidFrom) <= d) & (end > d)].sort_values("ValidFrom")
        # Er næste periodes tarif ikke offentliggjort endnu, bruges den seneste kendte
        return ok if len(ok) else df[pd.to_datetime(df.ValidFrom) <= d].sort_values("ValidFrom")
    out = {}
    for d in days:
        g = valid(grid, d).iloc[-1]
        p = pd.Series([g[f"Price{i}"] for i in range(1, 25)], dtype=float).ffill()
        lo, mid, hi = p.min(), p.median(), p.max()   # lav 0-6, spids 17-21, ellers høj
        fixed = valid(state, d).groupby("ChargeTypeCode").Price1.last().astype(float).sum()
        for h in range(24):
            out[(d, h)] = (lo if h < 6 else hi if 17 <= h < 21 else mid) + fixed + SUPPLIER_FEE
    return out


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


def daily_context(price, areas, wx, last_day):
    """Hvad man vidste pr. dag: ugeniveauer for nabopriser, vejr og nedbør. Bruger kun data til og med dagen."""
    days = pd.date_range(pd.Timestamp(price.index[0].tz_convert(TZ).date()), pd.Timestamp(last_day))

    def daily(s):
        return s.groupby(pd.to_datetime(s.index.tz_convert(TZ).date)).mean().reindex(days)
    c = pd.DataFrame(index=days)
    p = daily(price)
    c["trend"] = p.rolling(3, min_periods=2).mean() - p.rolling(7, min_periods=4).mean()
    hi = price.groupby(pd.to_datetime(price.index.tz_convert(TZ).date)).agg(lambda x: x.max() - x.min()).reindex(days)
    c["spread"] = hi.rolling(7, min_periods=4).mean()
    for a in ("DE", "NO2", "SE3", "SE4"):
        c[f"lvl_{a}"] = daily(areas[a]).rolling(7, min_periods=4).mean() if a in areas else np.nan
    f = features(wx, wx.index)
    c["_wind"] = daily(f.wind_sea + f.wind_land + f.wind_de).rolling(7, min_periods=4).mean()
    c["_sun"], c["_temp"] = (daily(f[k]).rolling(7, min_periods=4).mean() for k in ("sun_de", "temp"))
    r = "sydnorge_precipitation"
    c["rain_no"] = daily(wx[r]).rolling(30, min_periods=10).mean() if r in wx else np.nan
    return c


def with_level(f, lead, lvl, byh, ctx):
    f = f.copy()
    ref = pd.to_datetime(f.date) - pd.Timedelta(days=lead)
    f["lead"] = lead
    f["level"] = lvl.reindex(ref).values
    f["level_h"] = byh.stack().reindex(pd.MultiIndex.from_arrays([ref, f.hour])).values - f.level.values
    c = ctx.reindex(ref).set_index(f.index)
    for k in ("trend", "spread", "rain_no"):
        f[k] = c[k]
    for k in ("lvl_DE", "lvl_NO2", "lvl_SE3", "lvl_SE4"):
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


def cv(train, cfg, last_day, folds=4, days=28):
    """Fejl (kr/kWh inkl. moms) på fire perioder a 28 dage. Hver gang trænes kun på det, der lå før perioden."""
    d, out = pd.to_datetime(train.date), []
    for k in range(folds):
        hi = pd.Timestamp(last_day) - pd.Timedelta(days=days * k)
        lo = hi - pd.Timedelta(days=days)
        tr, te = train[d <= lo], train[(d > lo) & (d <= hi)]
        if d[d <= lo].nunique() < 90:
            break
        m = fit(tr, cfg, (None,), 150)[0]
        out.append(float((m.predict(te[feats(cfg)]) + te.level - te.price).abs().mean() * 1.25))
    return np.array(out)


def tune(train, last_day, old):
    """Afprøver kilder og indstillinger. En ændring beholdes kun, hvis den hjælper mindst 1 % og i de fleste perioder."""
    t = train[train.lead.isin([1, 3, 5, 7])]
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


def advice(rows, today):
    ws = best_windows(rows, CHARGE_HOURS)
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


def notify(title, body, at=None):
    topic = os.environ.get("NTFY_TOPIC", "").strip()
    if not topic:
        print("NTFY_TOPIC mangler, ingen notifikation sendt"); return False
    msg = {"topic": topic, "title": title, "message": body, "tags": ["electric_plug"]}
    if at is not None:
        msg["delay"] = str(int(at.timestamp()))
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    if "/" in repo:
        o, r = repo.split("/"); msg["click"] = f"https://{o.lower()}.github.io/{r}/"
    requests.post("https://ntfy.sh/", json=msg, timeout=30).raise_for_status()
    return True


def main():
    now = pd.Timestamp.now("UTC"); local = now.tz_convert(TZ); today = local.date()
    test = os.environ.get("TEST") == "true"
    DOCS.mkdir(exist_ok=True)
    load = lambda n, d: json.loads((DOCS / n).read_text()) if (DOCS / n).exists() else d
    state, log = load("state.json", {}), load("log.json", {})
    if state.get("notified") == str(today) and not test:
        print("Allerede sendt i dag"); return
    price, areas = fetch_prices()
    last_known = price.index[-1]
    if last_known.tz_convert(TZ).date() <= today and local.hour < 15 and not test:
        print("Morgendagens priser er ikke klar, prøver igen ved næste kørsel"); return
    wx = fetch_weather(now)
    try:   # ekstrakilder må aldrig vælte den daglige prognose
        wx = wx.join(fetch_weather(now, EXTRA_POINTS, "wind_speed_100m,temperature_2m,precipitation"))
    except Exception as e:
        print("Ekstra vejrpunkter mangler i dag:", e)

    last_day = last_known.tz_convert(TZ).date()
    lvl, byh = levels(price, last_day)
    ctx = daily_context(price, areas, wx[wx.index <= last_known], last_day)
    f = features(wx, price.index); f["price"] = price
    train = pd.concat([with_level(f, L, lvl, byh, ctx) for L in range(1, 9)]).dropna(subset=BASE + ["price"])

    # Ugentlig selvforbedring
    cfg = load("model.json", {})
    age = (pd.Timestamp(today) - pd.Timestamp(cfg.get("tuned", "2000-01-01"))).days
    if age >= TUNE_EVERY:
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

    models = fit(train, use)
    raw, rlo, rhi = (pd.Series(k.predict(X[feats(use)]) + X.level, X.index) for k in models)
    # De tre modeller trænes hver for sig og kan krydse hinanden. Sortering gør dem indbyrdes konsistente.
    q3 = np.sort(np.column_stack([rlo, raw, rhi]), axis=1)
    rlo, raw, rhi = (pd.Series(q3[:, i], X.index) for i in range(3))
    naive = X.level + X.level_h
    lf = log_frame(log, price)
    corr = learn_from_errors(lf)
    days_out = pd.Series([(t.date() - today).days for t in X.index.tz_convert(TZ)], X.index)
    w, k = (days_out.map(lambda L, i=i: corr.get(L, (1., 1.))[i]) for i in (0, 1))
    mid = naive + w * (raw - naive)
    lo, hi = mid - k * (raw - rlo), mid + k * (rhi - raw)

    tar = tariffs([today + timedelta(days=i) for i in range(9)])
    start = max(now.ceil("h"), pd.Timestamp(today).tz_localize(TZ).replace(hour=NOTIFY_HOUR).tz_convert("UTC"))
    rows = []
    for t in pd.date_range(start, stop, freq="1h", inclusive="left"):
        known = t in price.index; l = t.tz_convert(TZ); x = tar[(l.date(), l.hour)]
        a = lambda s: round(float((s[t] + x) * 1.25), 3)
        p = a(price if known else mid)
        rows.append({"t": t, "p": p, "lo": p if known else a(lo), "hi": p if known else a(hi), "known": known})

    title, body = advice(rows, today)
    print(title, "\n" + body, "\nTest:", bt)
    at = pd.Timestamp(today).tz_localize(TZ).replace(hour=NOTIFY_HOUR)
    sent = notify(title, body, None if test or now > at - pd.Timedelta(seconds=30) else at)
    if sent and not test:
        state["notified"] = str(today)

    log[str(today)] = {str(int(t.timestamp())): [round(float(z[t]), 3) for z in (raw, naive, rlo, rhi, mid)] for t in raw.index}
    log = dict(sorted(log.items())[-LOG_DAYS:])
    dump = lambda n, o: (DOCS / n).write_text(json.dumps(o, ensure_ascii=False, separators=(",", ":")))
    dump("state.json", state); dump("log.json", log); dump("model.json", cfg)
    dump("data.json", {"updated": now.isoformat(), "title": title, "body": body, "hours": CHARGE_HOURS,
         "backtest": bt, "accuracy": live_accuracy(lf),
         "learning": {"days": int(d.nunique()), "tuned": cfg.get("tuned"), "active": use["groups"], "tried": cfg.get("tried", []),
                      "corrected": sorted(corr)}, "rows": [{**r, "t": r["t"].isoformat()} for r in rows]})


if __name__ == "__main__":
    main()
