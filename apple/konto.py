"""Taler med Apples App Store Connect: tester nøglen og registrerer appens id'er, hvis de mangler.

Nøglen ligger i GitHub Secrets (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8) og må aldrig skrives ud. Loggen er offentlig.
"""
import os, re, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1/"
IDS = {"dk.lyngdallab.ladetid": "Ladetid", "dk.lyngdallab.ladetid.widget": "Ladetid widget"}   # skal passe med ios/project.yml

key_id, issuer, p8 = (os.environ[k].strip() for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8"))
print("Key ID har 10 tegn:", bool(re.fullmatch(r"[A-Z0-9]{10}", key_id)))
print("Issuer ID har rigtig form:", bool(re.fullmatch(r"[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", issuer)))
print("Nøglen har begge ender:", p8.startswith("-----BEGIN PRIVATE KEY-----"), p8.endswith("-----END PRIVATE KEY-----"))

try:
    now = int(time.time())
    token = jwt.encode({"iss": issuer, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, p8, algorithm="ES256", headers={"kid": key_id})
except Exception as e:
    sys.exit(f"Nøgleteksten kan ikke læses ({type(e).__name__})")   # kun fejlens type, så intet af nøglen havner i loggen


def ask(method, path, **kw):
    r = requests.request(method, API + path, headers={"Authorization": "Bearer " + token}, timeout=60, **kw)
    if not r.ok:
        sys.exit(f"Apple svarede {r.status_code} på {method} {path}: " + "; ".join(e.get("code", "") + " " + e.get("detail", "") for e in r.json().get("errors", [])))
    return r.json()


if __name__ == "__main__" and sys.argv[1:] == ["hold"]:   # holdets id til underskriften, skjult i loggen
    hold = ask("GET", "bundleIds?limit=200")["data"][0]["attributes"]["seedId"]
    print("::add-mask::" + hold)
    open(os.environ["GITHUB_ENV"], "a").write("HOLD=" + hold + "\n")
    sys.exit()

print("Apps:", [a["attributes"]["bundleId"] for a in ask("GET", "apps")["data"]])
print("Certifikater:", [c["attributes"]["certificateType"] for c in ask("GET", "certificates")["data"]])
have = {b["attributes"]["identifier"] for b in ask("GET", "bundleIds?limit=200")["data"]}
for ident, name in IDS.items():
    if ident not in have:
        ask("POST", "bundleIds", json={"data": {"type": "bundleIds", "attributes": {"identifier": ident, "name": name, "platform": "IOS"}}})
    print("Registreret:", ident, "(fandtes)" if ident in have else "(ny)")

# App Groups: det fælles rum, hvor widgetten læser stederne. Selve rummet skal oprettes og vælges på developer.apple.com
for b in ask("GET", "bundleIds?limit=200&include=bundleIdCapabilities")["data"]:
    if b["attributes"]["identifier"] in IDS:
        on = [c["attributes"]["capabilityType"] for c in ask("GET", f"bundleIds/{b['id']}/bundleIdCapabilities")["data"]]
        if "APP_GROUPS" not in on:
            ask("POST", "bundleIdCapabilities", json={"data": {"type": "bundleIdCapabilities", "attributes": {"capabilityType": "APP_GROUPS"},
                "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": b["id"]}}}}})
        print("Funktioner:", b["attributes"]["identifier"], on)

# TestFlight: en gruppe til kontoens egne brugere. De får hver ny udgave, så snart Apple er færdig med den
app = ask("GET", "apps?filter[bundleId]=dk.lyngdallab.ladetid")["data"][0]["id"]
groups = [g for g in ask("GET", f"apps/{app}/betaGroups")["data"] if g["attributes"]["isInternalGroup"]]
group = (groups or [ask("POST", "betaGroups", json={"data": {"type": "betaGroups", "attributes": {"name": "Egne telefoner", "isInternalGroup": True, "hasAccessToAllBuilds": True},
         "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]])[0]["id"]
if not ask("GET", f"betaGroups/{group}/betaTesters")["data"]:
    me = next(u["attributes"] for u in ask("GET", "users")["data"] if "ACCOUNT_HOLDER" in u["attributes"]["roles"])   # kontoens ejer; adressen skrives ikke ud
    ask("POST", "betaTesters", json={"data": {"type": "betaTesters", "attributes": {"email": me["username"], "firstName": me["firstName"], "lastName": me["lastName"]},
        "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group}]}}}})
print("Testere i gruppen:", [t["attributes"].get("state") for t in ask("GET", f"betaGroups/{group}/betaTesters")["data"]])
for _ in range(24):   # Apple bruger lidt tid på en ny udgave
    builds = ask("GET", f"builds?filter[app]={app}&sort=-uploadedDate&limit=3&include=buildBetaDetail")
    print("Udgaver:", [(b["attributes"]["version"], b["attributes"]["processingState"]) for b in builds["data"]], [d["attributes"].get("internalBuildState") for d in builds.get("included", [])], flush=True)
    if builds["data"] and builds["data"][0]["attributes"]["processingState"] != "PROCESSING":
        break
    time.sleep(20)

# Send invitationen, hvis Apple ikke selv har gjort det
for t in ask("GET", f"betaGroups/{group}/betaTesters")["data"]:
    if t["attributes"].get("state") == "NOT_INVITED" and builds["data"]:
        ask("POST", "betaTesterInvitations", json={"data": {"type": "betaTesterInvitations", "relationships": {
            "app": {"data": {"type": "apps", "id": app}}, "betaTester": {"data": {"type": "betaTesters", "id": t["id"]}}}}})
print("Testere nu:", [t["attributes"].get("state") for t in ask("GET", f"betaGroups/{group}/betaTesters")["data"]])
# Senest kørt efter udgave 2
