import requests,urllib.parse,time
for a in('Rådhuspladsen 2 8000','Rådhuspladsen 1 1550','Adelgade 44 8660','Algade 1 4500','Skolegade 1 6700','Torvet 1 6100','Store Torv 1 3700','Algade 1 4000'):
    r=requests.get('https://api.elnet.greenpowerdenmark.dk/api/supplierlookup/'+urllib.parse.quote(a),headers={'Origin':'https://lyngdal-lab.github.io','User-Agent':'Ladetid (privat elprisprognose, github.com/Lyngdal-Lab/Ladetid)'},timeout=40)
    print('SVAR',a,r.status_code,{k:v for k,v in r.headers.items() if k.lower().startswith('access') or k.lower()=='content-type'},r.text[:260].replace('\n',' '),flush=True);time.sleep(2)
