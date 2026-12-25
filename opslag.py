import requests,pandas as pd
P={'hornsrev':(55.5,7.8),'tyskebugt':(54.2,6.5),'jylland':(56.2,9.2),'nordtyskland':(53.5,9.5),'sydtyskland':(49.0,11.0),'sydsverige':(57,14),'holland':(53,5)}
q=','.join(f'{v}{k}' for v in('wind_speed_100m','shortwave_radiation','temperature_2m') for k in('','_previous_day1','_previous_day2','_previous_day3'))
j=requests.get('https://previous-runs-api.open-meteo.com/v1/forecast',params={'latitude':','.join(str(x[0]) for x in P.values()),'longitude':','.join(str(x[1]) for x in P.values()),'hourly':q,'wind_speed_unit':'ms','timezone':'Europe/Copenhagen','past_days':3,'forecast_days':3},timeout=120).json()
for n,l in zip(P,j):
    d=pd.DataFrame(l['hourly']);d=d.groupby(d.time.str[:10]).mean(numeric_only=True).round(1)
    for v in('wind_speed_100m','temperature_2m'):
        print('SVAR',n,v[:4],{i[5:]:[r.get(v+k) for k in('','_previous_day1','_previous_day2','_previous_day3')] for i,r in d.iterrows()})
for z in('de','dk'):
    try:
        e=requests.get('https://api.energidataservice.dk/dataset/DayAheadPrices',params={'start':'2026-12-23','limit':0,'filter':'{"PriceArea":["DK1","DK2","DE","NO2","SE3","SE4"]}','columns':'TimeDK,PriceArea,DayAheadPriceDKK'},timeout=120).json()['records'];d=pd.DataFrame(e);print('SVAR priser',(d.groupby([d.TimeDK.str[:10],'PriceArea']).DayAheadPriceDKK.mean()/1000).round(2).unstack().to_dict('index'));break
    except Exception as x:print('SVAR fejl',x)
