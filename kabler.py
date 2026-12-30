"""Samler meldinger om afbrydelser på Danmarks forbindelser til udlandet, så vi senere kan se, hvad man vidste på en given dag.

Bruges ikke i prognosen endnu. ENTSO-E viser kun den nyeste udgave af en melding, så hver ny udgave gemmes her med tidspunktet, vi
så den. Kører to gange om dagen (kabler.yml) og tilføjer kun linjer, der er nye, i data/afbrydelser.csv.
Kilde: ENTSO-E Transparency Platform, CC BY 4.0 (punkt 10.1.a og 10.1.b på listen over data til fri genbrug, 18.10.2023).

Kolonner: set = vi så meldingen, grænse = fra>til, type = planlagt/pludselig, status = A09 er aflyst, lavet = ENTSO-E's tidspunkt,
mw = ledig kapacitet som "tidspunkt=MW" ved hver ændring fra i går og 10 dage frem. Alle tider er UTC.
"""
import csv, io, json, os, re, sys, time, zipfile
import xml.etree.ElementTree as ET
from pathlib import Path
import pandas as pd, requests

KEY = os.environ.get("ENTSOE_TOKEN", "").strip()   # ligger under Settings > Secrets. Loggen er offentlig, så den må aldrig skrives ud
FILE = Path(__file__).parent / "data/afbrydelser.csv"
ZONES = {"DK1": "10YDK-1--------W", "DK2": "10YDK-2--------M", "NO2": "10YNO-2--------T", "SE3": "10Y1001A1001A46L",
         "SE4": "10Y1001A1001A47J", "DE": "10Y1001A1001A82H", "NL": "10YNL----------L", "GB": "10YGB----------A"}
LINKS = [("DK1", z) for z in ("NO2", "SE3", "DE", "NL", "GB", "DK2")] + [("DK2", "SE4"), ("DK2", "DE")]
FIELDS = ["set", "grænse", "id", "udgave", "type", "status", "lavet", "anlæg", "fra", "til", "mw"]
KIND = {"A53": "planlagt", "A54": "pludselig"}


def ask(a, b, start, end, offset=0):
    """Alle meldinger for strøm fra a til b. ENTSO-E svarer tit med en serverfejl, så der prøves fem gange"""
    for i in range(5):
        try:
            r = requests.get("https://web-api.tp.entsoe.eu/api", timeout=90, params={
                "securityToken": KEY, "documentType": "A78", "out_Domain": ZONES[a], "in_Domain": ZONES[b],
                "periodStart": f"{start:%Y%m%d%H%M}", "periodEnd": f"{end:%Y%m%d%H%M}", "offset": offset})
            if r.content[:2] == b"PK":
                z = zipfile.ZipFile(io.BytesIO(r.content))
                docs = [z.read(n) for n in z.namelist()]
                return docs + (ask(a, b, start, end, offset + 200) if len(docs) >= 200 and offset < 4800 else [])
            if "No matching data" in r.text:
                return []
            fault = str(r.status_code)
        except requests.RequestException as e:
            fault = type(e).__name__   # hele fejlteksten kan indeholde nøglen
        time.sleep(15 * (i + 1))
    raise RuntimeError(fault)


def read(doc, start, end):
    """Én melding som en linje til filen"""
    x = ET.fromstring(re.sub(rb'\sxmlns="[^"]+"', b"", doc, count=1))
    text = lambda path: (x.findtext(path) or "").strip()
    period = x.find("unavailability_Time_Period.timeInterval")
    points = {}
    for p in x.iter("Available_Period"):
        t0, step = pd.Timestamp(p.findtext("timeInterval/start")), pd.Timedelta(p.findtext("resolution"))
        for q in p.iter("Point"):
            points[t0 + (int(q.findtext("position")) - 1) * step] = float(q.findtext("quantity"))
    # Enkelte meldinger har ingen tal. Så skal rækken stadig have tidspunkter som indeks, ellers går sammenligningen nedenfor galt
    s = pd.Series(list(points.values()), pd.DatetimeIndex(list(points), tz="UTC"), dtype=float).sort_index()
    s = s[s != s.shift()]
    before = s[s.index <= start].tail(1)   # kapaciteten, der gælder ved vinduets begyndelse
    s = pd.concat([before, s[(s.index > start) & (s.index < end)]])
    names = sorted({(n.text or "").strip() for n in x.iter("name") if n.text})
    return {"id": text("mRID"), "udgave": text("revisionNumber"), "type": KIND.get(text("TimeSeries/businessType"), text("TimeSeries/businessType")),
            "status": text("docStatus/value"), "lavet": text("createdDateTime"), "anlæg": "; ".join(names)[:120],
            "fra": period.findtext("start") if period is not None else "", "til": period.findtext("end") if period is not None else "",
            "mw": " ".join(f"{t:%Y-%m-%dT%H:%M}={v:g}" for t, v in s.items())}


if __name__ == "__main__":
    if not KEY:
        sys.exit("ENTSOE_TOKEN mangler")
    now = pd.Timestamp.now("UTC").floor("min")
    start, end = now.floor("D") - pd.Timedelta(days=1), now.floor("D") + pd.Timedelta(days=11)
    old = list(csv.DictReader(FILE.open(encoding="utf-8"))) if FILE.exists() else []
    ids, answered = set(), []   # de meldinger, der findes lige nu, og de grænser, der svarede
    seen, new, faults = {(r["grænse"], r["id"], r["udgave"], r["status"]) for r in old}, [], []
    for a, b in [p for q in LINKS for p in (q, q[::-1])]:
        try:
            docs = ask(a, b, start, end)
        except RuntimeError as e:
            faults.append(f"{a}>{b}: {e}")
            continue
        answered.append(f"{a}>{b}")
        for d in docs:
            r = {"set": f"{now:%Y-%m-%dT%H:%MZ}", "grænse": f"{a}>{b}", **read(d, start, end)}
            ids.add(r["id"])
            key = (r["grænse"], r["id"], r["udgave"], r["status"])
            if key not in seen:
                seen.add(key)
                new.append(r)
    fresh = not FILE.exists()
    if new:
        with FILE.open("a", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, FIELDS)
            if fresh:
                w.writeheader()
            w.writerows(new)
    print(len(new), "nye udgaver. Grænser uden svar:", faults or "ingen")
    if len(faults) > 8:   # over halvdelen svarede ikke
        sys.exit("ENTSO-E svarer ikke")
    # cable_news() i forecast.py viser kun meldingerne, når de er tjekket for nylig
    (FILE.parent / "afbrydelser_tjekket.json").write_text(json.dumps(
        {"tjekket": f"{now:%Y-%m-%dT%H:%MZ}", "grænser": answered, "meldinger": sorted(ids)}, ensure_ascii=False, indent=0) + "\n")
