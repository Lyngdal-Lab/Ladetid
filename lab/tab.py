import requests,json,datetime as d
t=d.date.today()
r=requests.get('https://api.energidataservice.dk/dataset/DayAheadPrices',params={'start':str(t),'end':str(t+d.timedelta(2)),'limit':0,'columns':'TimeUTC,PriceArea,DayAheadPriceDKK','filter':json.dumps({'PriceArea':['DK1','DK2']}),'sort':'TimeUTC'},headers={'Origin':'https://lyngdal-lab.github.io','User-Agent':'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)'},timeout=60)
print('SVAR',r.status_code,len(r.content));print('SVAR',{k:v for k,v in r.headers.items() if k.lower().startswith('access') or k.lower() in('cache-control','retry-after','content-type')});print('SVAR',r.text[:500]);j=r.json()['records'];print('SVAR',len(j),j[-1])
