import requests,json,pandas as pd,os
os.makedirs('cache',exist_ok=True)
H={'User-Agent':'Ladetid (privat elprisprognose)'}
def g(u,**p):return requests.get(u,params=p,timeout=120,headers=H)
def sec(n,f):
    print('=====',n)
    try:f()
    except Exception as e:print('FEJL',type(e).__name__,str(e)[:300])
def prev():
    for v in('wind_speed_100m','wind_speed_80m','wind_speed_120m','wind_speed_10m','shortwave_radiation','temperature_2m'):
        for m in(None,'icon_seamless','ecmwf_ifs025','gfs_seamless'):
            p=dict(latitude=55.5,longitude=7.8,hourly=','.join(f'{v}_previous_day{k}' for k in(1,4,7)),start_date='2024-01-01',end_date='2026-12-20',timezone='GMT',wind_speed_unit='ms')
            if m:p['models']=m
            r=g('https://previous-runs-api.open-meteo.com/v1/forecast',**p);j=r.json()
            if r.status_code!=200:print(v,m,r.status_code,j);continue
            d=pd.DataFrame(j['hourly']).set_index('time');print(v,m,{c.split('_')[-1]:(round(d[c].notna().mean(),2),d[c].first_valid_index()) for c in d})
def gas():
    r=g('https://api.energidataservice.dk/dataset/GasDailyBalancingPrice',limit=5,sort='GasDay desc');print(r.status_code,r.text[:900])
    r=g('https://api.energidataservice.dk/dataset/GasDailyBalancingPrice',limit=0,start='2024-01-01');d=pd.DataFrame(r.json()['records']);print(d.shape,d.GasDay.min(),d.GasDay.max(),d.notna().mean().round(2).to_dict())
def co2():
    for u,p in [('https://energy-api.instrat.pl/api/prices/co2',dict(date_from='01-01-2024T00:00:00Z',date_to='22-12-2026T00:00:00Z')),('https://energy-instrat-api.azurewebsites.net/api/prices/co2',dict(all='1')),('https://public.eex-group.com/eex/eua-auction-report/emission-spot-primary-market-auction-report-2026-data.xlsx',{}),('https://public.eex-group.com/eex/eua-auction-report/emission-spot-primary-market-auction-report-2025-data.xlsx',{}),('https://www.eex.com/robots.txt',{})]:
        try:r=g(u,**p);print(u,r.status_code,r.headers.get('content-type'),len(r.content),repr(r.text[:300]) if 'xlsx' not in u else '')
        except Exception as e:print(u,type(e).__name__)
for n,f in[('VEJR',prev),('GAS',gas),('CO2',co2)]:sec(n,f)
