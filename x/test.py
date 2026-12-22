import requests,json,pandas as pd,io
H={'User-Agent':'Ladetid (privat elprisprognose)'}
g=lambda u,**p:requests.get(u,params=p,timeout=180,headers=H)
def sec(n,f):
    print('=====',n)
    try:f()
    except Exception as e:print('FEJL',type(e).__name__,str(e)[:300])
def u1():
    for u in ['https://www.edf.fr/doaat/export/light/csv','https://doaat.edf.fr/export/light/csv','https://doaat.edf.fr/indisponibilites/list']:
        try:
            r=g(u);print(u,r.status_code,r.headers.get('content-type'),len(r.content),r.url);print(repr(r.content.decode('latin-1')[:1800]))
        except Exception as e:print(u,type(e).__name__)
def u2():
    for u in ['https://opendata.edf.fr/robots.txt','https://opendata.edf.fr/api/explore/v2.1/catalog/datasets?limit=5']:
        r=g(u);print(u,r.status_code,r.text[:300])
    r=g('https://www.data.gouv.fr/api/1/datasets/',q='indisponibilites moyens de production EDF',page_size=8)
    for d in r.json()['data']:print(d['title'],d.get('last_update'),[(x['format'],x['url']) for x in d['resources'][:4]] if isinstance(d['resources'],list) else d['resources'])
def tar():
    out=[]
    r=g('https://api.energidataservice.dk/dataset/DatahubPricelist',limit=0,start='2026-10-01',end='2026-12-22',filter=json.dumps({"ChargeType":["D03"],"ResolutionDuration":["PT1H"]}));v=pd.DataFrame(r.json()['records'])
    v=v[(v.ValidTo.fillna('2099')>'2026-12-22')&(v.Price18.astype(float)>v.Price12.astype(float)*1.5)]
    print(v[['ChargeOwner','GLN_Number','ChargeTypeCode','Note','Price1','Price12','Price18','ValidFrom','ValidTo']].sort_values('ChargeOwner').to_string())
for n,f in [('DOAAT',u1),('GOUV',u2),('TARIF',tar)]:sec(n,f)
