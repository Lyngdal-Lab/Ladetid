"""Opslag: hvor friske er kilderne bag "Hvad påvirker prisen lige nu?"""
import requests,pandas as pd,forecast as F
def S(*a):print('SVAR',*a,flush=True)
d=pd.date_range(F.HISTORY_START,'2026-12-26')
r=requests.get('https://biapi.nve.no/magasinstatistikk/api/Magasinstatistikk/HentOffentligDataSisteUke',timeout=60)
if r.ok:
    for x in r.json():
        if x.get('omrnr') in(2,0) : S('NVE siste uke',{k:x.get(k) for k in('dato_Id','omrType','omrnr','iso_uke','fyllingsgrad','neste_Publiseringsdato','endring_fyllingsgrad')})
r=requests.get('https://biapi.nve.no/magasinstatistikk/api/Magasinstatistikk/HentOffentligDataMinMaxMedian',timeout=60)
if r.ok:S('NVE median uge 50-52',[(x['omrType'],x['omrnr'],x['iso_uke'],x['medianFyllingsGrad'],x['minFyllingsgrad'],x['maxFyllingsgrad']) for x in r.json() if x['omrnr']==2 and x['iso_uke'] in(50,51,52)])
h=F.hydro_table(d);S('hydro',h.tail(2).round(3).to_dict('list'))
u=F.fuel_table(d);S('fuel',u[['_gas','_co2']].tail(9).round(2).to_dict('list'))
o=F.fetch_outages();S('EDF nyeste melding',o['pub'].max(),'antal sidste 2 dage',(o['pub']>o['pub'].max()-pd.Timedelta(days=2)).sum());S('ude',F.nuclear_table(o,d).tail(2).round(1).to_dict('list'))
b=o.sort_values('ver').groupby('id').tail(1) if 0 else o[o.ver==o.groupby('id').ver.transform('max')];t=pd.Timestamp('2026-12-27 12:00');a=b[(b.start<=t)&(b.end>t)&~b.status.str.contains('nnul|upprim',na=False)];S('ude 27/12',a.status.unique().tolist(),round(a.groupby('unit').loss.max().sum()/1000,1),a.groupby('unit').loss.max().to_dict())
