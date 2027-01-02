"""Læser kladden hos Apple og viser, om noget mangler. Ændrer intet. Kontaktoplysninger skrives ikke ud, kun om de er udfyldt."""
import json, requests
import api
from api import ask


def maybe(path):
    """Som ask(), men giver None, hvis det ikke findes"""
    r = requests.get(path if path.startswith("http") else api.API + path, headers={"Authorization": "Bearer " + api.token}, timeout=60)
    return r.json() if r.ok else None


app = ask("GET", "apps?filter[bundleId]=dk.lyngdallab.ladetid")["data"][0]
a = app["id"]
print("TJEK app-id:", a)
print("TJEK app:", app["attributes"]["name"], "| rettigheder:", app["attributes"].get("contentRightsDeclaration"))
info = ask("GET", f"apps/{a}/appInfos?include=primaryCategory")["data"][0]
print("TJEK info:", {k: info["attributes"].get(k) for k in ("state", "appStoreAgeRating")}, info["relationships"]["primaryCategory"].get("data"))
v = ask("GET", f"apps/{a}/appStoreVersions?limit=1&include=build")["data"][0]
print("TJEK version:", {k: v["attributes"].get(k) for k in ("versionString", "appStoreState", "releaseType", "copyright")}, "| build:", bool(v["relationships"]["build"].get("data")))
r = (maybe(f"appStoreVersions/{v['id']}/appStoreReviewDetail") or {}).get("data") or {"attributes": {}}
print("TJEK kontakt udfyldt:", {k: bool(r["attributes"].get(k)) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail", "notes")}, "login:", r["attributes"].get("demoAccountRequired"))
p = maybe(f"appPriceSchedules/{a}/manualPrices?include=appPricePoint,territory")
print("TJEK pris:", [(x["type"], x["attributes"].get("customerPrice"), x["id"] if x["type"] == "territories" else "") for x in (p or {}).get("included", [])])
t = maybe(f"https://api.appstoreconnect.apple.com/v2/appAvailabilities/{a}/territoryAvailabilities?limit=200&include=territory")
print("TJEK lande:", [x["relationships"]["territory"]["data"]["id"] for x in (t or {}).get("data", []) if x["attributes"].get("available")])
b = ask("GET", f"builds?filter[app]={a}&sort=-uploadedDate&limit=3&include=buildBetaDetail")
print("TJEK TestFlight:", [x["attributes"]["version"] for x in b["data"]], [x["attributes"].get("externalBuildState") for x in b.get("included", [])])
# Indsendelserne til Apples kontrol, nyeste først
for x in (maybe(f"reviewSubmissions?filter[app]={a}&filter[platform]=IOS&limit=5") or {}).get("data", []):
    items = (maybe(f"reviewSubmissions/{x['id']}/items") or {}).get("data", [])
    print("TJEK indsendelse:", x["attributes"].get("state"), x["attributes"].get("submittedDate"), [i["attributes"].get("state") for i in items])
# Kør med [status] i beskeden
# læst 28.12.1250
# Læst 31-12 kl. 09

# Sidst aflæst 02.01.2027, da 1.4 blev frigivet

# Skærmbillederne i den nyeste version: antal færdige for hver skærmstørrelse
v = maybe(f"apps/{a}/appStoreVersions?limit=1")["data"][0]
for t in maybe(f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]:
    sets = maybe(f"appStoreVersionLocalizations/{t['id']}/appScreenshotSets")["data"]
    print("TJEK billeder:", v["attributes"]["versionString"], {x["attributes"]["screenshotDisplayType"]: [p["attributes"]["assetDeliveryState"]["state"] for p in maybe(f"appScreenshotSets/{x['id']}/appScreenshots")["data"]].count("COMPLETE") for x in sets},
          "| nyt:", len(t["attributes"].get("whatsNew") or ""), "tegn")
