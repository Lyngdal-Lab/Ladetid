"""Henter Energinets målte udveksling på udlandskablerne (5 min) og gemmer højeste/laveste/snit pr. time i flow.csv."""
import requests, time, pandas as pd
U='https://api.energidataservice.dk/dataset/ElectricityProdex5MinRealtime'
C=['ExchangeGreatBelt','ExchangeGermany','ExchangeNetherlands','ExchangeGreatBritain','ExchangeNorway','ExchangeSweden']
out=[]
for m in pd.period_range('2022-10','2026-12',freq='M'):
    for i in range(6):
        try:
            r=requests.get(U,params=dict(start=f'{m}-01',end=f'{m+1}-01',limit=0,columns=','.join(['Minutes5UTC','PriceArea']+C)),timeout=90)
            if r.ok: break
        except Exception: pass
        time.sleep(15)
    if not r.ok: print('SVAR fejl',m,r.status_code,flush=True); continue
    d=pd.DataFrame(r.json()['records'])
    if d.empty: print('SVAR tom',m,flush=True); continue
    d['t']=pd.to_datetime(d.Minutes5UTC).dt.floor('h')
    g=d.groupby(['PriceArea','t'])[C].agg(['min','max']).round(0); g.columns=[a[8:]+'_'+b for a,b in g.columns]
    out.append(g); print('SVAR',m,len(d),flush=True); time.sleep(3)
    pd.concat(out).to_csv('flow.csv.gz')
