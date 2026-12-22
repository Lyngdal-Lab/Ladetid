import requests,json,pandas as pd
g=lambda u,**p:requests.get(u,params=p,timeout=180)
def sec(n,f):
    print('=====',n)
    try:f()
    except Exception as e:print('FEJL',type(e).__name__,str(e)[:300])
def edf():
    b='https://opendata.edf.fr/api/explore/v2.1/catalog/datasets/disponibilite-du-parc-nucleaire-d-edf-sa-present-passe-et-previsionnel'
    r=g(b);print(r.status_code);m=r.json();print([(f['name'],f['type']) for f in m['fields']],m['metas']['default'].get('records_count'),m['metas']['default'].get('data_processed'),m['metas']['default'].get('license'))
    r=g(b+'/exports/json');print(r.status_code,len(r.content));d=pd.DataFrame(r.json());print(d.shape);print(d.head(3).T.to_string());print(d.describe(include='all').T.iloc[:,:8].to_string())
def nve():
    r=g('https://biapi.nve.no/magasinstatistikk/api/Magasinstatistikk/HentOffentligData');d=pd.DataFrame(r.json());print(d.shape,d.dato_Id.min(),d.dato_Id.max());print(d[(d.omrType=='EL')&(d.omrnr==2)].sort_values('dato_Id').tail(3).to_string())
    r=g('https://biapi.nve.no/magasinstatistikk/api/Magasinstatistikk/HentOffentligDataMinMaxMedian');d=pd.DataFrame(r.json());print(d.shape);print(d[(d.omrType=='EL')&(d.omrnr==2)].head(2).T.to_string())
def ec():
    r=g('https://api.energy-charts.info/public_power',country='fr',start='2025-10-01',end='2026-12-22');print(r.status_code,len(r.content));j=r.json();n=[x for x in j['production_types'] if x['name']=='Nuclear'][0]['data'];s=pd.Series(n,pd.to_datetime(j['unix_seconds'],unit='s'),dtype=float);print(s.resample('30D').mean())
def tar():
    r=g('https://api.energidataservice.dk/dataset/DatahubPricelist',limit=0,start='2026-10-01',end='2026-10-02',filter=json.dumps({"ChargeType":["D03"],"ResolutionDuration":["PT1H"]}))
    d=pd.DataFrame(r.json()['records']);print(d.shape)
    r=g('https://api.energidataservice.dk/dataset/DatahubPricelist',limit=0,filter=json.dumps({"ChargeType":["D03"],"ResolutionDuration":["PT1H"]}))
    d=pd.DataFrame(r.json()['records']);print(d.shape,list(d.columns))
    v=d[(d.ValidFrom<='2026-12-22')&((d.ValidTo.fillna('2099')>'2026-12-22'))].copy()
    v=v[v.Price18>v.Price12.astype(float)*1.5]
    print(v[['ChargeOwner','GLN_Number','ChargeTypeCode','Note','Price1','Price12','Price18','ValidFrom','ValidTo']].sort_values('ChargeOwner').to_string())
for n,f in [('EDF',edf),('NVE',nve),('EC',ec),('TARIF',tar)]:sec(n,f)
