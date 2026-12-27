"""Lægger teksterne fra appstore.md ind som kladde i App Store Connect. Sender intet til kontrol og udgiver intet."""
import re
from pathlib import Path
from api import ask

text = (Path(__file__).with_name("appstore.md")).read_text()
parts = {k.split(" (")[0]: v.strip() for k, v in re.findall(r"## (.+?)\n\n(.*?)(?=\n\n## |\Z)", text, re.S)}
fixed = dict(x[2:].split(": ", 1) for x in parts["Faste valg"].splitlines())
app = ask("GET", "apps?filter[bundleId]=dk.lyngdallab.ladetid")["data"][0]["id"]


def put(kind, ident, **attrs):
    return ask("PATCH", f"{kind}/{ident}", json={"data": {"type": kind, "id": ident, "attributes": attrs}})


def danish(kind, parent, rel):
    """Den danske tekstside. Laves, hvis den mangler"""
    have = [x for x in ask("GET", f"{rel}/{parent}/{kind}")["data"] if x["attributes"]["locale"] == "da"]
    one = {"appInfos": "appInfo", "appStoreVersions": "appStoreVersion"}[rel]
    return (have or [ask("POST", kind, json={"data": {"type": kind, "attributes": {"locale": "da"} | ({"name": parts["Navn"]} if rel == "appInfos" else {}),
            "relationships": {one: {"data": {"type": rel, "id": parent}}}}})["data"]])[0]["id"]


# Navn, undertitel, privatlivspolitik og kategori
info = ask("GET", f"apps/{app}/appInfos")["data"][0]["id"]
put("appInfoLocalizations", danish("appInfoLocalizations", info, "appInfos"),
    name=parts["Navn"], subtitle=parts["Undertitel"], privacyPolicyUrl=fixed["Privatlivspolitik"])
ask("PATCH", f"appInfos/{info}", json={"data": {"type": "appInfos", "id": info, "relationships": {"primaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}}}}})

# Versionen: tekster, og at den først udgives, når Rasmus selv trykker på knappen
v = ask("GET", f"apps/{app}/appStoreVersions?limit=1")["data"][0]
version = v["id"]
put("appStoreVersions", version, copyright=fixed["Copyright"], releaseType="MANUAL")
put("appStoreVersionLocalizations", danish("appStoreVersionLocalizations", version, "appStoreVersions"),
    description=parts["Beskrivelse"], keywords=parts["Søgeord"], promotionalText=parts["Kampagnetekst"], supportUrl=fixed["Support"],
    # "Nyt i denne version" findes ikke for den allerførste version
    **({} if v["attributes"]["versionString"] == "1.0" else {"whatsNew": parts["Nyt i denne version"]}))
print("Kladde:", parts["Navn"], "|", v["attributes"]["versionString"], v["attributes"]["appStoreState"])

# Beskeden til Apples kontrol. Navn, telefon og mail skriver Rasmus selv ind; de hører ikke hjemme i et offentligt projekt
r = ask("GET", f"appStoreVersions/{version}/appStoreReviewDetail").get("data")
notes = {"notes": parts["Besked til Apples kontrol"], "demoAccountRequired": False}
if r:
    put("appStoreReviewDetails", r["id"], **notes)
else:
    ask("POST", "appStoreReviewDetails", json={"data": {"type": "appStoreReviewDetails", "attributes": notes,
        "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version}}}}})
print("Besked til Apples kontrol lagt ind")

# TestFlight: beskrivelsen, testerne ser
for x in ask("GET", f"apps/{app}/betaAppLocalizations")["data"]:
    old = x["attributes"].get("description") or ""
    if "Eludsigten" in old:   # appens første navn
        put("betaAppLocalizations", x["id"], description=old.replace("Eludsigten", "Ladetid"))
print("Navn hos Apple:", ask("GET", f"apps/{app}")["data"]["attributes"]["name"])
