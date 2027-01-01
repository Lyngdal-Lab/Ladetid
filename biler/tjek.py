"""Kontrollerer docs/biler.txt, før den kommer ud til alle. Brug: python3 biler/tjek.py [den gamle udgave]
Stopper med en fejl, hvis noget er galt. Appen afviser selv en liste, der er ødelagt, for kort eller ældre end sin egen."""
import re, sys, collections
from pathlib import Path

def read(p):
    t = Path(p).read_text()
    return int(re.search(r"^# version: (\d{8})$", t, re.M)[1]), [l.split("|") for l in t.splitlines() if l and l[0] != "#"]

v, L = read(Path(__file__).parents[1] / "docs/biler.txt")
bad = []
for x in L:
    if len(x) != 6: bad.append(("skal have 6 felter", x)); continue
    m, model, u, y, k, a = x
    if not m or not model or x != [s.strip() for s in x]: bad.append(("tomt navn eller ekstra mellemrum", x))
    if not re.fullmatch(r"20\d\d-(20\d\d)?", y) or (y[5:] and y[5:] < y[:4]): bad.append(("årgange", x))
    if not re.fullmatch(r"\d+(\.\d+)?", k) or not 10 <= float(k) <= 200: bad.append(("kWh skal være 10-200", x))
    if re.search(r"[<>{}]|https?:", "".join(x)): bad.append(("ulovlige tegn", x))
bad += [("står to gange", k) for k, n in collections.Counter(tuple(x[:4]) for x in L).items() if n > 1]
if len(sys.argv) > 1:
    ov, O = read(sys.argv[1])
    new, old = {tuple(x[:4]): x[4] for x in L}, {tuple(x[:4]): x[4] for x in O}
    gone, added, changed = old.keys() - new.keys(), new.keys() - old.keys(), [k for k in old.keys() & new.keys() if old[k] != new[k]]
    print("Nye:", len(added), "| fjernet, omdøbt eller fået slutår:", len(gone), "| ændret kWh:", len(changed))
    for k in sorted(added): print("  +", " ".join(k), new[k])
    for k in sorted(gone): print("  -", " ".join(k), old[k])
    for k in sorted(changed): print("  ~", " ".join(k), old[k], "->", new[k])
    if (added or gone or changed) and v <= ov: bad.append(("versionen skal sættes til dags dato", v))
    # En udgave, der bare har fået et slutår, er ikke fjernet
    names = {k[:3] for k in new}
    gone = {k for k in gone if k[:3] not in names}
    if len(gone) > 15 or len(changed) > 15 or len(added) > 60: bad.append(("for mange ændringer på én gang", len(gone)))
print("version", v, "|", len(L), "batterier |", len({x[0] for x in L}), "mærker")
for b in bad: print("FEJL", *b)
sys.exit(bool(bad))
