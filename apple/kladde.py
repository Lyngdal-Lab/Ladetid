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


# Versionsnummeret følger ios/project.yml. Er den seneste version udgivet, laves en ny kladde
number = re.search(r'MARKETING_VERSION: "(.+?)"', (Path(__file__).parents[1] / "ios/project.yml").read_text())[1]
v = ask("GET", f"apps/{app}/appStoreVersions?limit=1")["data"][0]
if v["attributes"]["appStoreState"] == "READY_FOR_SALE" and v["attributes"]["versionString"] != number:
    ask("POST", "appStoreVersions", json={"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": number, "releaseType": "MANUAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
    print("Ny kladde:", number)

# Navn, undertitel, privatlivspolitik og kategori. Der er to sæt, når en version er udgivet: det udgivne og kladden
info = next(x["id"] for x in ask("GET", f"apps/{app}/appInfos")["data"] if x["attributes"]["state"] != "READY_FOR_DISTRIBUTION")
put("appInfoLocalizations", danish("appInfoLocalizations", info, "appInfos"),
    name=parts["Navn"], subtitle=parts["Undertitel"], privacyPolicyUrl=fixed["Privatlivspolitik"])
ask("PATCH", f"appInfos/{info}", json={"data": {"type": "appInfos", "id": info, "relationships": {"primaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}}}}})

# Versionen: tekster, og at den først udgives, når Rasmus selv trykker på knappen
v = ask("GET", f"apps/{app}/appStoreVersions?limit=1")["data"][0]
version = v["id"]
assert v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "REJECTED", "METADATA_REJECTED", "DEVELOPER_REJECTED"), "Versionen kan ikke rettes nu"
# Den nyeste udgave med det nummer vælges
if v["attributes"]["versionString"] != number:
    v = put("appStoreVersions", version, versionString=number)["data"]
build = ask("GET", f"builds?filter[app]={app}&filter[preReleaseVersion.version]={number}&filter[processingState]=VALID&sort=-uploadedDate&limit=1")["data"][0]
ask("PATCH", f"appStoreVersions/{version}", json={"data": {"type": "appStoreVersions", "id": version, "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
print("Udgave valgt:", number, "build", build["attributes"]["version"])
put("appStoreVersions", version, copyright=fixed["Copyright"], releaseType="MANUAL")
put("appStoreVersionLocalizations", danish("appStoreVersionLocalizations", version, "appStoreVersions"),
    description=parts["Beskrivelse"], keywords=parts["Søgeord"], promotionalText=parts["Kampagnetekst"], supportUrl=fixed["Support"],
    # "Nyt i denne version" findes ikke, før en version har ligget i App Store
    **({} if not any(x["attributes"]["appStoreState"] in ("READY_FOR_SALE", "REPLACED_WITH_NEW_VERSION") for x in ask("GET", f"apps/{app}/appStoreVersions")["data"]) else {"whatsNew": parts["Nyt i denne version"]}))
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

# Kontrol: læs det tilbage, som Apple har gemt
w = ask("GET", f"appStoreVersions/{version}?include=build")
n = ask("GET", f"appStoreVersions/{version}/appStoreReviewDetail")["data"]["attributes"]["notes"]
print("TJEK:", w["data"]["attributes"]["versionString"], w["data"]["attributes"]["appStoreState"], w["data"]["attributes"]["releaseType"],
      "| build", [x["attributes"]["version"] for x in w.get("included", [])], "| noter ens:", n.strip() == parts["Besked til Apples kontrol"], len(n), "tegn")
# Version 1.2 lagt i kladden 30.12.2026
# Version 1.3 lagt i kladden 1.1.2027
# Version 1.4 lagt i kladden 1.1.2027
# Version 1.5 lagt i kladden 2.1.2027
# Version 1.5 med TREFORs nye tider lagt i kladden 2.1.2027
# Version 1.6 lagt i kladden 2.1.2027
