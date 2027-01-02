"""Sender kladden til Apples kontrol. Køres kun med [send] i beskeden, og kun når Rasmus har sagt ja til netop den version.
Først kontrolleres alt. Mangler noget, stopper den uden at sende. Udgivelsen er manuel, så Rasmus trykker selv på Release."""
import re
from pathlib import Path
from api import ask

PICS = {"APP_IPHONE_67": 6, "APP_IPHONE_61": 6, "APP_IPAD_PRO_3GEN_129": 3, "APP_WATCH_SERIES_10": 3}   # skal passe med billeder.py
app = ask("GET", "apps?filter[bundleId]=dk.lyngdallab.ladetid")["data"][0]["id"]
number = re.search(r'MARKETING_VERSION: "(.+?)"', (Path(__file__).parents[1] / "ios/project.yml").read_text())[1]
w = ask("GET", f"apps/{app}/appStoreVersions?limit=1&include=build")
v, a = w["data"][0], w["data"][0]["attributes"]
build = [x["attributes"]["version"] for x in w.get("included", []) if x["type"] == "builds"]
text = next(x for x in ask("GET", f"appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"] if x["attributes"]["locale"] == "da")
pics = {s["attributes"]["screenshotDisplayType"]: [p["attributes"]["assetDeliveryState"]["state"] for p in ask("GET", f"appScreenshotSets/{s['id']}/appScreenshots")["data"]]
        for s in ask("GET", f"appStoreVersionLocalizations/{text['id']}/appScreenshotSets")["data"]}
c = ask("GET", f"appStoreVersions/{v['id']}/appStoreReviewDetail")["data"]["attributes"]
checks = {"version": a["versionString"] == number, "kladde": a["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED"), "manuel udgivelse": a["releaseType"] == "MANUAL",
          "build": len(build) == 1, "nyt i versionen": bool(text["attributes"].get("whatsNew")), "billeder": pics == {k: ["COMPLETE"] * n for k, n in PICS.items()},
          "kontakt": all(c.get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail", "notes"))}
print("KONTROL:", number, "build", build, checks, pics)
assert all(checks.values()), "Noget mangler. Intet er sendt"
open_ones = [x for x in ask("GET", f"reviewSubmissions?filter[app]={app}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&limit=5")["data"]]
s = (open_ones or [ask("POST", "reviewSubmissions", json={"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
     "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]])[0]["id"]
if not ask("GET", f"reviewSubmissions/{s}/items")["data"]:
    ask("POST", "reviewSubmissionItems", json={"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": s}}, "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
r = ask("PATCH", f"reviewSubmissions/{s}", json={"data": {"type": "reviewSubmissions", "id": s, "attributes": {"submitted": True}}})
print("SENDT:", r["data"]["attributes"].get("state"), r["data"]["attributes"].get("submittedDate"))
# Sendt efter Rasmus' ja: version 1.1, 30.12.2026
# Sendt efter Rasmus' ønske i stedet for 1.1: version 1.2, 30.12.2026
# Sendt efter Rasmus' ja: version 1.3 med iPad og Apple Watch, 1.1.2027
# Sendt efter Rasmus' ønske i stedet for 1.3: version 1.4, 1.1.2027
# Sendt efter Rasmus' ja: version 1.5, 2.1.2027
# Sendt efter Rasmus' ønske i stedet for build 130: version 1.5 med TREFORs nye tider, 2.1.2027
# Sendt efter Rasmus' ja i stedet for 1.5: version 1.6, 2.1.2027
