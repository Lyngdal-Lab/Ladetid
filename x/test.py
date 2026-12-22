import requests,json,pandas as pd,io,re
H={'User-Agent':'Ladetid (privat elprisprognose)'}
g=lambda u,**p:requests.get(u,params=p,timeout=280,headers=H)
def show(n,d):
    print('=====',n,d.shape);print(list(d.columns));print(d.head(2).T.to_string())
def go():
    r=g('https://www.edf.fr/doaat/export/light/csv')
    for enc in('utf-8','cp1252'):
        try:t=r.content.decode(enc);print('enc',enc);break
        except UnicodeDecodeError:pass
    d=pd.read_csv(io.StringIO(t.split('\n',1)[1]),sep=';',decimal=',');show('LIVE',d)
    n=d[d['Filière'].str.startswith('Nucl')]
    for c in('Status','Type','Cause'):print(n[c].value_counts().head(12).to_string())
    print(n[['Date de début','Date de fin','Date de publication']].agg(['min','max']).to_string())
    print('enheder',n.Nom.nunique());m=n.groupby('Nom')['Puissance maximale (MW)'].max();print(m.sum());print(n[n.Status!='Active'].groupby('Status').size())
    k=n[n['Puissance disponible (MW)'].notna()];x=k.groupby('Identifiant');print(x.size().describe());i=x.size().idxmax();print(k[k.Identifiant==i].drop(columns=['Information complémentaire']).tail(5).to_string())
    for s in ['historique-des-indisponibilites-des-moyens-de-production-de-edf-sa-depuis-2015','indisponibilites-des-moyens-de-production-edf-sa']:
        b='https://opendata.edf.fr/data-fair/api/v1/datasets/'+s
        r=g(b);print('=====',s,r.status_code)
        j=r.json();print({k:j.get(k) for k in('count','dataUpdatedAt','license','frequency')},[f['key'] for f in j.get('schema',[])])
        r=g(b+'/lines',size=2);print(r.status_code,r.text[:1500])
        r=g(b+'/raw');print(r.status_code,len(r.content),repr(r.content[:700].decode('utf-8','replace')))
        try:
            t=r.content.decode('utf-8','replace');sep=';' if t[:500].count(';')>t[:500].count(',') else ','
            d=pd.read_csv(io.StringIO(t),sep=sep,low_memory=False);print(d.shape)
            for c in d.columns:
                if 'date' in c.lower():print(c,d[c].dropna().astype(str).min(),d[c].dropna().astype(str).max())
        except Exception as e:print('FEJL',e)
go()
