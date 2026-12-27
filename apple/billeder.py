"""Lægger skærmbillederne fra apple/billeder ind som kladde i App Store Connect og vælger den nyeste udgave af appen. Sender intet til kontrol."""
import hashlib, time
from pathlib import Path
import requests
from api import ask

SIZES = {"stor": "APP_IPHONE_67", "mellem": "APP_IPHONE_61"}   # 1320x2868 og 1206x2622
app = ask("GET", "apps?filter[bundleId]=dk.lyngdallab.ladetid")["data"][0]["id"]
version = ask("GET", f"apps/{app}/appStoreVersions?limit=1")["data"][0]
assert version["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION", "Versionen er ikke en kladde"
text = next(x["id"] for x in ask("GET", f"appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"] if x["attributes"]["locale"] == "da")
sets = {s["attributes"]["screenshotDisplayType"]: s["id"] for s in ask("GET", f"appStoreVersionLocalizations/{text}/appScreenshotSets")["data"]}

for prefix, kind in SIZES.items():
    if kind not in sets:
        sets[kind] = ask("POST", "appScreenshotSets", json={"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": kind},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": text}}}}})["data"]["id"]
    have = {s["attributes"]["fileName"]: s for s in ask("GET", f"appScreenshotSets/{sets[kind]}/appScreenshots")["data"]}
    for f in sorted(Path(__file__).with_name("billeder").glob(prefix + "-*.jpg")):
        data = f.read_bytes()
        md5 = hashlib.md5(data).hexdigest()
        if f.name in have:
            if have[f.name]["attributes"].get("sourceFileChecksum") == md5:
                print(f.name, "findes"); continue
            ask("DELETE", f"appScreenshots/{have[f.name]['id']}")   # billedet er lavet om
        s = ask("POST", "appScreenshots", json={"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sets[kind]}}}}})["data"]
        for o in s["attributes"]["uploadOperations"]:
            requests.request(o["method"], o["url"], headers={h["name"]: h["value"] for h in o["requestHeaders"]},
                             data=data[o["offset"]:o["offset"] + o["length"]], timeout=120).raise_for_status()
        ask("PATCH", f"appScreenshots/{s['id']}", json={"data": {"type": "appScreenshots", "id": s["id"], "attributes": {"uploaded": True, "sourceFileChecksum": md5}}})

# Rækkefølgen i App Store følger tallet i filnavnet (1-5)
for kind in SIZES.values():
    pics = sorted(ask("GET", f"appScreenshotSets/{sets[kind]}/appScreenshots")["data"], key=lambda x: x["attributes"]["fileName"])
    ask("PATCH", f"appScreenshotSets/{sets[kind]}/relationships/appScreenshots", json={"data": [{"type": "appScreenshots", "id": x["id"]} for x in pics]})

build = next(b for b in ask("GET", f"builds?filter[app]={app}&sort=-uploadedDate&limit=1")["data"])
ask("PATCH", f"appStoreVersions/{version['id']}", json={"data": {"type": "appStoreVersions", "id": version["id"], "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
print("Udgave valgt:", build["attributes"]["version"])
time.sleep(45)
for kind in SIZES.values():
    print(kind, [(s["attributes"]["fileName"], s["attributes"]["assetDeliveryState"]["state"], s["attributes"]["assetDeliveryState"].get("errors")) for s in ask("GET", f"appScreenshotSets/{sets[kind]}/appScreenshots")["data"]])
t = ask("GET", f"appStoreVersionLocalizations/{text}")["data"]["attributes"]
print("Tekst hos Apple:", t["description"][:60], "| eftermiddag:", "i løbet af eftermiddagen" in t["description"], "|", len(t["keywords"].encode()))
print("TestFlight-udgave:", build["attributes"]["version"], build["attributes"]["processingState"])
