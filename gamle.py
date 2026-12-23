import json,time,requests,pandas as pd,forecast as F
parts=[]
for y in range(2016,2024):
    for n in range(8):
        r=requests.get(F.EDS+'Elspotprices',params={'start':f'{y}-01-01','end':f'{y+1}-01-01','limit':0,'columns':'HourUTC,PriceArea,SpotPriceDKK,SpotPriceEUR'},headers=F.UA,timeout=180)
        if r.status_code==200:break
        w=int(r.headers.get('Retry-After') or 120);print(y,r.status_code,'venter',w,flush=True);time.sleep(min(w,600)+5)
    r.raise_for_status();d=pd.DataFrame(r.json()['records']);print(y,len(d),flush=True);parts.append(d);time.sleep(75)
d=pd.concat(parts);d['v']=d.SpotPriceDKK.astype(float).fillna(d.SpotPriceEUR.astype(float)*7.45)/1000
p=d.assign(t=pd.to_datetime(d.HourUTC,utc=True)).groupby(['t','PriceArea']).v.mean().unstack()
e=pd.Timestamp(json.load(open('docs/history.json'))['start'],unit='s',tz='UTC')
p=p[p.index<e];p=p.reindex(pd.date_range(p.index[0],e,freq='1h',inclusive='left'))
p.round(5).to_csv(F.DATA/'prices_2016_2023.csv.gz');(F.DOCS/'history_old.json').write_text(F.history_json(p));print('gemt',p.shape)
