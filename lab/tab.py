import requests,time,json,pandas as pd
UA={'User-Agent':'ladetid (github.com/Lyngdal-Lab/ladetid)'}
def get(u,q,n=5):
    for i in range(n):
        r=requests.get(u,params=q,headers=UA,timeout=180)
        if r.status_code==200 and r.content:return r.json()
        print('SVAR vent',u[-40:],r.status_code,len(r.content),r.text[:120].replace('\n',' '),flush=True);time.sleep(65)
E='https://api.energidataservice.dk/dataset/TransmissionLines'
s=get(E,{'limit':3});print('SVAR',s['total'],s['records'][0],flush=True)
o=get(E,{'limit':1,'sort':'HourUTC asc'});print('SVAR aeldst',o and o['records'][0]['HourUTC'],flush=True);time.sleep(30)
c=[k for k in s['records'][0] if k in('HourUTC','PriceArea','ConnectedArea') or 'Capacity' in k]
j=get(E,{'start':'2024-01-01','limit':0,'columns':','.join(c)})
if j:
    d=pd.DataFrame(j['records']);print('SVAR',d.shape,d.HourUTC.min(),d.HourUTC.max(),d.groupby(['PriceArea','ConnectedArea']).size().to_dict(),flush=True);d.to_pickle('lab/linjer.pkl.gz')
P=[]
for land in('de','fr','se','no','dk','nl'):
    for y in(2024,2025,2026):
        j=get('https://api.energy-charts.info/public_power',{'country':land,'start':f'{y}-01-01','end':f'{y}-12-31' if y<2026 else '2026-12-22'})
        time.sleep(32)
        if not j:continue
        t=pd.to_datetime(j['unix_seconds'],unit='s',utc=True);x=pd.DataFrame({p['name']:pd.Series(p['data'],t,dtype=float) for p in j['production_types']}).resample('1h').mean()
        print('SVAR',land,y,x.shape,x.index[-1],list(x.columns),flush=True);x.columns=[land+'|'+k for k in x];P.append(x)
a=pd.concat([pd.concat([p for p in P if p.columns[0][:2]==l]) for l in {p.columns[0][:2] for p in P}],axis=1);a.astype('float32').to_pickle('lab/kraft.pkl.gz');print('SVAR ialt',a.shape)
