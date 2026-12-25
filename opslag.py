import requests,datetime as D,csv,gzip,time,collections,concurrent.futures as cf
K=['DK1','DK2','SE4','DK1_SK','DK1_SB','DK2_SB','DK1_KS','DK1_DE','DK2_KO','DK1_CO','NO2_ND','NO2_NK','SE4_SP','SE4_NB','SE4_BC']
s0=D.datetime(2024,10,29);E=D.datetime(2026,12,27);S=[]
while s0<E:S.append(s0);s0+=D.timedelta(days=10)
def hent(a):
    n,s=a;e=min(s+D.timedelta(days=10),E);out=[];skip=0
    while 1:
        for i in range(5):
            try:
                r=requests.get(f'https://publicationtool.jao.eu/nordic/api/data/{n}',params={'FromUtc':f'{s:%Y-%m-%dT%H:%M:%S}.000Z','ToUtc':f'{e:%Y-%m-%dT%H:%M:%S}.000Z','Filter':'{}','Skip':skip,'Take':2000},timeout=90);r.raise_for_status();d=r.json()['data'];break
            except Exception as x:
                if i==4:print('SVAR fejl',n,s,repr(x)[:120]);return out
                time.sleep(10*(i+1))
        out+=d;skip+=len(d)
        if len(d)<2000:return out
with gzip.open('jao.csv.gz','wt') as f:
    w=csv.writer(f);A=collections.defaultdict(lambda:collections.defaultdict(list))
    with cf.ThreadPoolExecutor(2) as x:R=list(zip([(n,s) for n in('maxNetPos','netPos') for s in S],x.map(hent,[(n,s) for n in('maxNetPos','netPos') for s in S])))
    for (n,_),d in R:
        for q in d:
            t=q['dateTimeUtc'][:13]
            for k in K:
                for p in(('min_','max_') if n=='maxNetPos' else ('hub_',)):
                    v=q.get(p+k)
                    if v is not None:A[t][p+k].append(float(v))
    C=[p+k for k in K for p in('min_','max_','hub_')];w.writerow(['t']+C)
    for t in sorted(A):w.writerow([t]+[round(sum(A[t][c])/len(A[t][c])) if A[t][c] else '' for c in C])
print('SVAR timer',len(A),min(A),max(A))
