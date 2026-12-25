"""Opslag: hvilke data om udlandskabler har Energinet, og hvor friske er de?"""
import requests, json, time
B='https://api.energidataservice.dk/'
def S(*a): print('SVAR',*a,flush=True)
def g(u,**p):
    time.sleep(2); r=requests.get(B+u,params=p,timeout=30)
    try: return r.status_code,r.json()
    except Exception: return r.status_code,r.text[:300]
for n in ['PowerSystemRightNow','Transmissionlines','ElectricityBalanceNonv','ElectricityProdex5MinRealtime','ForeignExchange','ExchangeCapacity','DayAheadCapacity','CountertradeIntraday','ProductionConsumptionSettlement']:
    try: c,j=g('dataset/'+n,limit=1); S(n,c,json.dumps(j)[:1500])
    except Exception as e: S(n,repr(e)[:200])
# Udveksling med Norge omkring de to fejl (20. og 24. december)
try:
    c,j=g('dataset/PowerSystemRightNow',start='2026-12-17',end='2026-12-26',limit=0,columns='Minutes1UTC,Exchange_DK1_NO,Exchange_DK1_DE,Exchange_DK1_SE,Exchange_DK1_GB,Exchange_DK1_NL')
    h={}
    for r in j['records']: h.setdefault(r['Minutes1UTC'][:10],[]).append(r)
    for d in sorted(h):
        S(d,{k[13:]:(round(min(v)),round(max(v))) for k in h[d][0] if k.startswith('Ex') for v in [[r[k] for r in h[d] if r[k] is not None]] if v})
except Exception as e: S('flow',repr(e)[:200],str(j)[:300])
