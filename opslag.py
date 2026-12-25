import requests,json,collections
P={'hornsrev':(55.5,7.8),'tyskebugt':(54.2,6.5),'jylland':(56.2,9.2),'nordtyskland':(53.5,9.5),'sydtyskland':(49.0,11.0),'sydsverige':(57,14),'holland':(53,5)}
q=','.join(f'{v}{k}' for v in('wind_speed_100m','shortwave_radiation','temperature_2m') for k in('','_previous_day1','_previous_day2','_previous_day3'))
j=requests.get('https://previous-runs-api.open-meteo.com/v1/forecast',params={'latitude':','.join(str(x[0]) for x in P.values()),'longitude':','.join(str(x[1]) for x in P.values()),'hourly':q,'wind_speed_unit':'ms','timezone':'Europe/Copenhagen','past_days':3,'forecast_days':3},timeout=120).json()
def dag(t,x):
    a=collections.defaultdict(list)
    for u,y in zip(t,x):
        if y is not None:a[u[5:10]].append(y)
    return {k:round(sum(y)/len(y),1) for k,y in a.items()}
for n,l in zip(P,j):
    h=l['hourly']
    for v in('wind_speed_100m','shortwave_radiation','temperature_2m'):
        t=[dag(h['time'],h[v+k]) for k in('','_previous_day1','_previous_day2','_previous_day3')]
        print('SVAR',n,v[:4],{k:[x.get(k) for x in t] for k in t[0]})
e=requests.get('https://api.energidataservice.dk/dataset/DayAheadPrices',params={'start':'2026-12-22','limit':0,'filter':'{"PriceArea":["DK1","DK2","DE","NO2","SE3","SE4"]}','columns':'TimeDK,PriceArea,DayAheadPriceDKK'},timeout=120).json()['records']
a=collections.defaultdict(list)
for x in e:a[(x['TimeDK'][5:10],x['PriceArea'])].append(x['DayAheadPriceDKK'] or 0)
for k in sorted({k[0] for k in a}):print('SVAR pris',k,{z:round(sum(a[(k,z)])/len(a[(k,z)])/1000,2) for z in('DK1','DK2','DE','NO2','SE3','SE4') if (k,z) in a})
