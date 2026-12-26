"""Lægger vores widgets direkte ind i den simulerede iPhones hjemmeskærm (kun til test, mens telefonen er slukket).

Tilføjer man dem i brugerfladen, går Apples egen hjemmeskærm ned i simulatoren på GitHubs langsomme Mac (SBHRippleSimulation).
Kort-widgetten, som altid ligger der fra start, bruges som skabelon. Brug: python3 laeg_widget.py <mappen data/Library/SpringBoard>"""
import copy, glob, json, plistlib, sys, uuid

APP, EXT, KIND = "dk.lyngdallab.ladetid", "dk.lyngdallab.ladetid.widget", "Ladetid"


def ours(x, key=""):
    """Skifter Kort ud med Ladetid overalt i skabelonen"""
    if isinstance(x, dict):
        return {k: ours(v, k) for k, v in x.items()}
    if isinstance(x, list):
        return [ours(v, key) for v in x]
    if key == "uniqueIdentifier":
        return str(uuid.uuid4()).upper()
    if isinstance(x, str) and x.startswith("com.apple.Maps"):
        return APP if "container" in key.lower() else EXT if x != "com.apple.Maps" else KIND
    return x


for f in glob.glob(sys.argv[1] + "/*IconState*.plist"):
    s = plistlib.load(open(f, "rb"))
    print("FIL", f, list(s))
    for page in s.get("iconLists", []):
        i = next((i for i, x in enumerate(page) if isinstance(x, dict) and "com.apple.Maps" in json.dumps(x, default=str)), None)
        if i is None:
            continue
        print("SKABELON", json.dumps(page[i], default=str))
        wide, small = ours(copy.deepcopy(page[i])), ours(copy.deepcopy(page[i]))
        wide["gridSize"], small["gridSize"] = "medium", "small"
        page[i:i + 1] = [wide, small]
        print("NY", json.dumps(wide, default=str))
        break
    plistlib.dump(s, open(f, "wb"), fmt=plistlib.FMT_BINARY)
