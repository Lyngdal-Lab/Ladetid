"""Opslag: hvilke data om udlandskabler har Energinet, og hvor friske er de?"""
import requests, json, time
B='https://api.energidataservice.dk/'
def g(u,**p):
    for i in range(3):
        r=requests.get(B+u,params=p,timeout=60)
        if r.status_code!=429: break
        time.sleep(20)
    try: return r.status_code,r.json()
    except Exception: return r.status_code,r.text[:200]
def S(*a): print('SVAR',*a,flush=True)
for n in ['Transmissionlines','TransmissionLines','PowerSystemRightNow','ExchangeCapacity','ElectricityBalanceNonv','ElectricityProdex5MinRealtime','ForeignExchange','ProductionConsumptionSettlement','InterconnectorCapacity','ExchangeSchedule','CountertradeIntraday','DayAheadCapacity']:
    for sort in ['TimeUTC desc','HourUTC desc','Minutes1UTC desc','Minutes5UTC desc']:
        c,j=g('dataset/'+n,limit=1,sort=sort)
        if c==200 and isinstance(j,dict): S(n,j.get('total'),json.dumps(j['records'][:1])[:1500]); break
        if c==404: S(n,404); break
        time.sleep(1)
    else: S(n,c,str(j)[:200])
c,j=g('meta/datasets'); S('meta',c,str(j)[:300])
if c==200:
    L=j if isinstance(j,list) else j.get('result',j.get('datasets',[]))
    for d in L:
        t=json.dumps(d).lower()
        if any(w in t for w in['exchange','capacity','transmission','interconn']): S('ds',d.get('datasetName') or d.get('name'),'|',d.get('title'),'|',str(d.get('description'))[:160])
