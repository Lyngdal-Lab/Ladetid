import requests,datetime as D,csv,time,concurrent.futures as cf
K=['DK1','DK2','SE4','DK1_SK','DK1_SB','DK2_SB','DK1_KS','DK1_DE','DK2_KO','DK1_CO','NO2_ND','NO2_NK','SE4_SP','SE4_NB','SE4_BC']
s=D.date(2024,10,31);T=[]
while s<=D.date(2026,12,26):T.append(s);s+=D.timedelta(days=1)
S=requests.Session()
def hent(a):
    n,s=a
    for i in range(4):
        try:
            r=S.get(f'https://publicationtool.jao.eu/nordic/api/data/{n}',params={'FromUtc':f'{s}T11:00:00.000Z','ToUtc':f'{s}T12:00:00.000Z','Filter':'{}','Skip':0,'Take':1},timeout=40);r.raise_for_status();return r.json()['data'][:1]
        except Exception as x:time.sleep(5*(i+1))
    return []
J=[(n,s) for s in T for n in('maxNetPos','netPos')];t=time.time()
with cf.ThreadPoolExecutor(4) as x:Q=dict(zip(J,x.map(hent,J)))
with open('jao.csv','w') as f:
    w=csv.writer(f);C=[p+k for k in K for p in('min_','max_','hub_')];w.writerow(['t']+C)
    for s in T:
        d={}
        for n in('maxNetPos','netPos'):
            for z in Q[(n,s)]:d|=z
        w.writerow([s]+[d.get(c) for c in C])
print('SVAR dage',len(T),'tomme',sum(not v for v in Q.values()),round(time.time()-t),'s')
