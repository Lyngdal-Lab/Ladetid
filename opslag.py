"""Henter Energinets målte udveksling pr. time (afregning) + 5-minutters data for de seneste to uger. Gemmes i flow.csv.gz."""
import requests, time, pandas as pd
B='https://api.energidataservice.dk/dataset/'
def g(n,s,e,c):
    for i in range(5):
        t=time.time()
        try:
            r=requests.get(B+n,params=dict(start=s,end=e,limit=0,columns=','.join(c)),timeout=60); print('SVAR',n,s,r.status_code,len(r.content),round(time.time()-t),'s',flush=True)
            if r.ok: time.sleep(65); return pd.DataFrame(r.json()["records"])
        except Exception as x: print('SVAR',n,s,repr(x)[:80],round(time.time()-t),'s',flush=True)
        time.sleep(65)
N={'ExchangeGreatBelt_MWh':'GreatBelt','ExchangeGE_MWh':'Germany','ExchangeNL_MWh':'Netherlands','ExchangeGB_MWh':'GreatBritain','ExchangeNO_MWh':'Norway','ExchangeSE_MWh':'Sweden'}
a=pd.concat([g('ProductionConsumptionSettlement',f'{y}-01-01',f'{y+1}-01-01',['HourUTC','PriceArea']+list(N)) for y in (2023,2024,2025,2026)]).rename(columns=N)
a['t']=pd.to_datetime(a.HourUTC); L=list(N.values()); a=a.groupby(['PriceArea','t'])[L].mean()
P={'Exchange'+k:k for k in L}
b=g('ElectricityProdex5MinRealtime','2026-12-08','2026-12-27',['Minutes5UTC','PriceArea']+list(P)).rename(columns=P)
b['t']=pd.to_datetime(b.Minutes5UTC).dt.floor('h'); b=b.groupby(['PriceArea','t'])[L].mean()
j=a.join(b,rsuffix='_5',how='inner'); print('SVAR tjek ens fortegn',{k:round(j[k].corr(j[k+'_5']),3) for k in L})
x=a.combine_first(b).round(0); x.to_csv('flow.csv.gz'); print('SVAR',x.shape,x.index[-1],x.loc['DK1'].Norway.resample('D').agg(['min','max']).tail(8).to_dict('list'))
