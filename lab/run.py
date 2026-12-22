"""Årstest: samme data til alle modeller, rigtige arkiverede vejrudsigter, gentræning hver måned."""
import os, sys, time, json, warnings
warnings.filterwarnings("ignore")
import numpy as np, pandas as pd, requests
import forecast as F
from sklearn.linear_model import LassoLarsIC
from sklearn.preprocessing import RobustScaler
from joblib import Parallel, delayed
os.makedirs("cache", exist_ok=True)
NOW = pd.Timestamp.now("UTC"); TZ = F.TZ
t0 = time.time()
say = lambda *a: print(f"[{time.time()-t0:5.0f}s]", *a, flush=True)

def prev_chunk(s, e):
    f = f"cache/prev_{s:%Y%m%d}_{e:%Y%m%d}.pkl"
    if not os.path.exists(f):
        out = []
        for pts, var in ((F.POINTS, F.VARS), (F.EXTRA_POINTS, "wind_speed_100m,temperature_2m")):
            names = ",".join(f"{v}_previous_day{k}" for v in var.split(",") for k in range(1, 8))
            for i in range(6):
                try:
                    out.append(F._weather("https://previous-runs-api.open-meteo.com/v1/forecast", pts, names,
                               {"start_date": f"{s:%Y-%m-%d}", "end_date": f"{e:%Y-%m-%d}"})); break
                except Exception as ex:
                    say("venter", s.date(), repr(ex)[:120]); time.sleep(45)
        pd.concat(out, axis=1).astype("float32").to_pickle(f)
    say(f); return pd.read_pickle(f)

def prev_weather(end):
    from concurrent.futures import ThreadPoolExecutor
    s, jobs = pd.Timestamp("2024-03-10", tz="UTC"), []
    while s < end:
        e = min(s + pd.Timedelta(days=59), end); jobs.append((s, e)); s = e + pd.Timedelta(days=1)
    with ThreadPoolExecutor(3) as ex: d = pd.concat(ex.map(lambda j: prev_chunk(*j), jobs))
    return {k: d[[c for c in d if c.endswith(f"previous_day{k}")]].rename(columns=lambda c: c.replace(f"_previous_day{k}", "")) for k in range(1, 8)}

def fuels(days):
    g = pd.DataFrame(F.get(F.EDS + "GasDailyBalancingPrice", {"start": "2024-01-01", "limit": 0, "columns": "GasDay,EEXSpotIndexEUR_MWh,THEPriceDKK_kWh"})["records"])
    g = g.set_index(pd.to_datetime(g.GasDay)).sort_index().EEXSpotIndexEUR_MWh.astype(float)
    r = requests.get("https://energy-api.instrat.pl/api/prices/co2", params={"date_from": "01-01-2024T00:00:00Z", "date_to": f"{NOW:%d-%m-%Y}T00:00:00Z"}, headers=F.UA, timeout=60); r.raise_for_status(); c = pd.DataFrame(r.json())
    c = c.set_index(pd.to_datetime(c.date).dt.tz_localize(None).dt.normalize()).sort_index().price.astype(float).groupby(level=0).last()
    # kendt dagen før: referencedagen er i morgen, prognosen laves i dag, seneste sikre tal er fra i går
    al = pd.date_range("2024-01-01", days[-1])
    g, c = g.reindex(al).ffill(limit=7), c.reindex(al).ffill(limit=10)
    say("gas", g.dropna().index[0].date(), round(g.iloc[-3], 1), "co2", c.dropna().index[0].date(), round(c.iloc[-3], 1))
    ccgt = (2 * g + .4 * c) * 7.46 / 1000
    x = pd.DataFrame({"ccgt": ccgt, "ccgt_d": ccgt - ccgt.rolling(7, min_periods=3).mean(), "gas": g, "co2": c}).shift(2)
    return x.reindex(days)

END = pd.Timestamp("2026-12-20", tz="UTC")
if not os.path.exists("cache/base.pkl"):
    prices = F.fetch_prices(); say("priser", prices.shape)
    last_day = prices.DK1.dropna().index[-1].tz_convert(TZ).date(); days = pd.date_range(F.HISTORY_START, last_day)
    fu = fuels(days); say(fu.tail(2).to_string())
    ext = F.nuclear_table(F.fetch_outages(), days).join(F.hydro_table(days).drop(columns="_fill")).join(fu)
    pd.to_pickle((prices, F.fetch_weather(NOW), ext, last_day), "cache/base.pkl"); say("grunddata ok")
prices, wx, ext, last_day = pd.read_pickle("cache/base.pkl")
pw = prev_weather(END); say("vejrudsigter", pw[1].shape, round(float(pw[7].notna().mean().mean()), 3))
if "hent" in sys.argv: sys.exit()
MODEL = json.load(open("docs/model.json"))
FUEL = ["ccgt", "ccgt_d", "ccgt_rel"]
TAR = lambda h: np.where(h < 6, .0615, np.where((h >= 17) & (h < 21), .5539, .1846)) + .123

def lear_fit_predict(tr, te, cols):
    tr = tr.dropna(subset=cols + ["price"]); te_ok = te.dropna(subset=cols)
    if len(tr) < 150 or not len(te_ok): return pd.Series(dtype=float)
    a, b = RobustScaler(), (tr.price - tr.level).to_numpy()
    med, sc = np.median(b), np.median(np.abs(b - np.median(b))) * 1.4826 + 1e-6
    Xa = np.clip(np.nan_to_num(a.fit_transform(tr[cols])), -8, 8); Xb = np.clip(np.nan_to_num(a.transform(te_ok[cols])), -8, 8)
    m = LassoLarsIC(criterion="aic", max_iter=2000).fit(Xa, np.arcsinh((b - med) / sc))
    return pd.Series(np.sinh(np.clip(m.predict(Xb), -6, 6)) * sc + med + te_ok.level.to_numpy(), te_ok.index)

def run(area):
    price, areas = prices[area].dropna(), prices.drop(columns=area)
    lvl, byh = F.levels(price, last_day)
    ctx = F.daily_context(price, areas, wx[wx.index <= price.index[-1]], last_day, ext)
    def frame(L, w):
        f = F.features(w, price.index); f["price"] = price
        f = F.with_level(f, L, lvl, byh, ctx); ref = pd.to_datetime(f.date) - pd.Timedelta(days=L)
        for c in ("ccgt", "ccgt_d"): f[c] = ctx[c].reindex(ref).values
        f["ccgt_rel"] = f.ccgt - f.level; f["ref"] = ref.values
        return f
    perfect = pd.concat([frame(L, wx) for L in range(1, 8)], keys=range(1, 8), names=["L", "t"])
    real = pd.concat([frame(L, pw[min(L + 1, 7)]) for L in range(1, 8)], keys=range(1, 8), names=["L", "t"])
    # døgnpriser den sidst kendte dag og ugen før, til LEAR
    hp = price.groupby([pd.to_datetime(price.index.tz_convert(TZ).date), price.index.tz_convert(TZ).hour]).mean().unstack().ffill(axis=1)
    hp.columns = [f"h{c}" for c in hp]
    lag = {f"{c}_{k}": hp[c].shift(k) for k in (0, 1) for c in hp}
    lag = pd.DataFrame(lag); H = [c for c in lag]
    for d in (perfect, real):
        d.dropna(subset=["level", "level_h"], inplace=True)
        d["date"] = pd.to_datetime(d.date)
        # samme time samme ugedag senest kendt = forskernes simple gæt
        back = d["date"] - pd.to_timedelta(np.where(d.lead <= 7, 7, 14), unit="D")
        d["naiv7"] = byraw(price).reindex(pd.MultiIndex.from_arrays([back, d.hour])).values
        for c in H: d[c] = lag[c].reindex(d.ref).values.astype("float32") - d.level.values
        for k in range(7): d[f"dow{k}"] = (d.dow == k).astype("float32")
    real = real.dropna(subset=["wind_sea", "sun_de", "temp", "price"]); perfect = perfect.dropna(subset=["wind_sea", "price"])
    cfg = {**F.DEFAULT, **{k: MODEL[area][k] for k in F.DEFAULT}}
    base = F.feats(cfg)
    WX = ["wind_sea", "wind_land", "wind_de", "sun_dk", "sun_de", "temp", "wind_day", "sun_day", "wind_uk", "wind_baltic", "wind_se", "wind_nl", "wind_rel", "sun_rel", "temp_rel"]
    LC = WX + ["level", "level_h", "trend", "spread", "hol"] + F.GROUPS["Priser i nabolandene"] + ["hyd_no2", "hyd_change", "nuc_out", "nuc_delta"] + [f"dow{k}" for k in range(7)] + H
    LC = [c for c in LC if real[c].notna().mean() > .5]
    end = pd.Timestamp(last_day) - pd.Timedelta(days=1); starts = pd.date_range(end - pd.DateOffset(months=12), end, freq="MS")
    starts = [end - pd.DateOffset(months=12)] + list(starts); outs = []
    def gb(tr, te, cols, q=None):
        y, age = tr.price - tr.level, (tr.date.max() - tr.date).dt.days
        w = None if not cfg["half_life"] else .5 ** (age / cfg["half_life"])
        m = F.HGB(loss="absolute_error", max_iter=250, learning_rate=.06, max_leaf_nodes=cfg["leaves"], min_samples_leaf=80, l2_regularization=1., random_state=0).fit(tr[cols], y, sample_weight=w)
        return pd.Series(m.predict(te[cols]) + te.level, te.index)
    for a, b in zip(starts, starts[1:] + [end + pd.Timedelta(days=1)]):
        if a >= b: continue
        te = real[(real.date >= a) & (real.date < b)]; cut = a - pd.Timedelta(days=1)
        trp, trr = perfect[perfect.date < cut], real[real.date < cut]
        o = te[["price", "level", "level_h", "naiv7", "hour", "date", "ref", "lead"]].copy()
        o["ugesnit"] = te.level + te.level_h
        o["nu"] = gb(trp, te, base)
        o["gbm_vejr"] = gb(trr, te, base)
        o["gbm_vejr_br"] = gb(trr, te, base + FUEL)
        for name, cols in (("lear", LC), ("lear_br", LC + FUEL)):
            jobs = [(g, te[(te.lead == k[0]) & (te.hour == k[1])], cols) for k, g in trr.groupby(["lead", "hour"])]
            o[name] = pd.concat(Parallel(-1)(delayed(lear_fit_predict)(*j) for j in jobs))
        outs.append(o); say(area, a.date(), "nu", round((o.nu - o.price).abs().mean(), 3), "gbm+vejr", round((o.gbm_vejr - o.price).abs().mean(), 3), "lear", round((o.lear - o.price).abs().mean(), 3))
    o = pd.concat(outs)
    for c, fb in (("lear", "gbm_vejr"), ("lear_br", "gbm_vejr_br")): o[c] = o[c].fillna(o[fb])
    o["gbm+lear"] = (o.gbm_vejr + o.lear) / 2; o["gbm+lear+br"] = (o.gbm_vejr_br + o.lear_br) / 2
    o["alle4"] = (o.gbm_vejr + o.lear + o.gbm_vejr_br + o.lear_br) / 4
    o = o.dropna(subset=["naiv7"]); M = ["naiv7", "ugesnit", "nu", "gbm_vejr", "gbm_vejr_br", "lear", "lear_br", "gbm+lear", "gbm+lear+br", "alle4"]
    err = o[M].sub(o.price, axis=0).abs(); tot = err.mean()
    print(f"\n== {area}  {o.date.min().date()} til {o.date.max().date()}, {len(o)} timer")
    print(pd.DataFrame({"MAE kr inkl moms": tot * 1.25, "EUR/MWh": tot / 7.46 * 1000, "rMAE": tot / tot.naiv7, "mod nu %": (tot / tot.nu - 1) * 100}).round(3).to_string())
    print("MAE pr. dage frem (1 = i overmorgen), kr inkl. moms"); print((err.groupby(o.lead).mean() * 1.25).round(3).T.to_string())
    q = err.groupby(o.date.dt.to_period("Q")).mean(); print("pr. kvartal"); print((q * 1.25).round(3).T.to_string())
    # valg af 4 timer i træk blandt kendt døgn + 6 prognosedøgn
    o = o.reset_index(); res = {m: [] for m in M}; best, known, avg = [], [], []
    hpx = byraw(price)
    for ref, g in o[o.lead <= 6].groupby("ref"):
        g = g.sort_values("t")
        if len(g) < 143: continue
        k = hpx.loc[ref].to_numpy() if ref in hpx.index.get_level_values(0) else None
        if k is None or len(k) < 23: continue
        ht = np.r_[np.arange(len(k)), g.hour]; act = (np.r_[k, g.price] + TAR(ht)) * 1.25
        win = lambda v: np.convolve(v, np.ones(4) / 4, "valid"); A = win(act)
        best.append(A.min()); known.append(A[:len(k) - 3].min()); avg.append(act.mean())
        for m in M: res[m].append(A[np.argmin(win((np.r_[k, g[m]] + TAR(ht)) * 1.25))])
    print("Pris for 4 timers opladning, kr/kWh:", len(best), "dage. Bedst mulige", round(np.mean(best), 3), "| kun kendte priser", round(np.mean(known), 3), "| tilfældigt", round(np.mean(avg), 3))
    print(pd.Series({m: np.mean(v) for m, v in res.items()}).round(3).to_string())

def byraw(p):
    l = p.index.tz_convert(TZ); s = p.groupby([pd.to_datetime(l.date), l.hour]).mean(); return s
for a in F.AREAS: run(a)
