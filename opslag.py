"""Opslag: hvornår er CO2-prisen sidst opdateret hos Instrat?"""
import requests
for a,b in(('01-11-2026','26-12-2026'),('01-12-2026','31-12-2026')):
    r=requests.get('https://energy-api.instrat.pl/api/prices/co2',timeout=60,params={'date_from':a+'T00:00:00Z','date_to':b+'T00:00:00Z'})
    j=r.json() if r.ok else r.text[:200];print('SVAR',r.status_code,len(j),[(x['date'][:10],x['price']) for x in j[-14:]] if r.ok else j,flush=True)
