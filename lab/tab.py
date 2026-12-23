import requests,json,time,datetime as d
t=d.date.today();O={'Origin':'https://lyngdal-lab.github.io'};E='https://api.energidataservice.dk/dataset/DayAheadPrices'
Q={'start':str(t),'end':str(t+d.timedelta(2)),'limit':0,'columns':'TimeUTC,PriceArea,DayAheadPriceDKK','filter':'{"PriceArea":["DK1","DK2"]}'}
app={'User-Agent':'ladetid (github.com/Lyngdal-Lab/ladetid)'}
for n,q,h in(('som appen + Origin',Q,{**app,**O}),('uden Origin',Q,app),('uden filter',{k:v for k,v in Q.items() if k!='filter'},{**app,**O}),('med sort',{**Q,'sort':'TimeUTC'},{**app,**O})):
    r=requests.get(E,params=q,headers=h,timeout=60)
    print('SVAR',n,r.status_code,len(r.content),{k:v for k,v in r.headers.items() if k.lower().startswith('access') or k.lower() in('cache-control','retry-after','content-type','server','vary')},r.text[:160].replace('\n',' '),flush=True)
    try:j=r.json()['records'];print('SVAR ',len(j),j[0],j[-1])
    except Exception as e:print('SVAR ',repr(e)[:80])
    time.sleep(20)
