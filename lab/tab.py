import requests,datetime as d
t=d.date.today()+d.timedelta(1);O={'Origin':'https://lyngdal-lab.github.io','User-Agent':'ladetid (github.com/Lyngdal-Lab/ladetid)'}
for day in(t,t+d.timedelta(1)):
  for a in('DK1','DK2'):
    r=requests.get(f'https://www.elprisenligenu.dk/api/v1/prices/{day:%Y/%m-%d}_{a}.json',headers=O,timeout=60)
    print('SVAR',day,a,r.status_code,len(r.content),{k:v for k,v in r.headers.items() if k.lower().startswith('access') or k.lower() in('cache-control','content-type','last-modified')},flush=True)
    if r.ok:j=r.json();print('SVAR ',len(j),j[0],j[-1],'snit',round(sum(x['DKK_per_kWh'] for x in j)/len(j)*1.25,3))
