"""Trækker den version tilbage, der venter på Apples kontrol. Køres kun med [fortryd] i beskeden, og kun når Rasmus har bedt om det."""
import time
from api import ask

app = ask("GET", "apps?filter[bundleId]=dk.lyngdallab.ladetid")["data"][0]["id"]
version = lambda: ask("GET", f"apps/{app}/appStoreVersions?limit=1")["data"][0]["attributes"]
print("FØR:", version()["versionString"], version()["appStoreState"])
for s in ask("GET", f"reviewSubmissions?filter[app]={app}&filter[platform]=IOS&filter[state]=WAITING_FOR_REVIEW&limit=5")["data"]:
    ask("PATCH", f"reviewSubmissions/{s['id']}", json={"data": {"type": "reviewSubmissions", "id": s["id"], "attributes": {"canceled": True}}})
for _ in range(12):   # det tager Apple lidt tid
    if version()["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED"):
        break
    time.sleep(10)
print("EFTER:", version()["versionString"], version()["appStoreState"])
# Trukket tilbage efter Rasmus' ønske: version 1.1, 30.12.2026
# Trukket tilbage efter Rasmus' ønske, erstattes af 1.4: version 1.3, 1.1.2027
# Trukket tilbage efter Rasmus' ønske: 1.5 build 130, 2.1.2027, for at få TREFORs nye tider med
# Trukket tilbage efter Rasmus' ønske, erstattes af 1.6: version 1.5 build 139, 2.1.2027
