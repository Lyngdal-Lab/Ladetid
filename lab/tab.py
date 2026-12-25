import requests,time,os,subprocess,concurrent.futures as cf,numpy as np,pandas as pd
UA={'User-Agent':'Ladetid (privat elprisprognose, github.com/Lyngdal-Lab/Ladetid)'};U='https://previous-runs-api.open-meteo.com/v1/forecast'
G=[('hornsrev',55.5,7.8),('tyskebugt',54.2,6.5),('jylland',56.2,9.2),('nordtyskland',53.5,9.5),('oestersoe',55.0,13.0),('holland',53.0,5.0)]
N=[('ditmarsken',54.2,9.0),('emsland',52.8,7.4),('mecklenburg',53.8,12.3),('brandenburg',52.6,13.3),('sachsenanhalt',51.9,11.6),('paderborn',51.6,8.8),('eifel',50.1,7.1),('bayern',48.7,12.4),('hollandland',52.4,5.6),('nordsverige',63.5,16.5)]
def hent(pts,var,model,a,b):
    names=[f'{v}_previous_day{k}' for v in var for k in range(1,8)]
    for i in range(8):
        try:
            r=requests.get(U,params={'latitude':','.join(str(p[1]) for p in pts),'longitude':','.join(str(p[2]) for p in pts),'hourly':','.join(names),'models':model,'wind_speed_unit':'ms','timezone':'GMT','start_date':a,'end_date':b},headers=UA,timeout=100)
            if r.ok:break
            print('SVAR vent',model,a,r.status_code,r.text[:100],flush=True)
        except Exception as e:print('SVAR vent',repr(e)[:80],flush=True)
        time.sleep(20+20*i)
    r.raise_for_status();o={}
    for p,l in zip(pts,r.json(),strict=True):
        t=pd.to_datetime(l['hourly']['time'],utc=True)
        for n in names:o[f'{model}|{p[0]}|{n}']=pd.Series(l['hourly'][n],t,dtype='float32')
    return pd.DataFrame(o)
W=['wind_speed_100m'];E=pd.Timestamp('2026-12-22');os.makedirs('lab/v',exist_ok=True)
J=[(N[:5],W+['shortwave_radiation'],'best_match'),(N[5:],W+['shortwave_radiation'],'best_match')]+[(p,W,m) for m in('ecmwf_ifs025','gfs_seamless') for p in(G+N[:2],N[2:])]
def job(a):
    x=hent(*a);time.sleep(4);return x
for s in pd.date_range('2024-03-01',E,freq='MS')[::-1]:   # nyeste måned først; hver måned gemmes med det samme
    f=f'lab/v/{s:%Y%m}.npz'
    if os.path.exists(f):continue
    t=time.time();e=min(s+pd.offsets.MonthEnd(0),E)
    with cf.ThreadPoolExecutor(2) as x:d=pd.concat(list(x.map(job,[(*j,f'{s:%Y-%m-%d}',f'{e:%Y-%m-%d}') for j in J])),axis=1)
    i=pd.DataFrame({c:(d[c]*(1 if 'short' in c else 10)).round() for c in d}).fillna(-9999).astype('int16')
    np.savez_compressed(f,v=i.to_numpy(),c=np.array(i.columns,dtype='U'),t=i.index.as_unit('s').asi8)
    subprocess.run('git add lab/v && git commit -qm "Vejrarkiv til test" && git push -q',shell=True,check=True)
    print('SVAR',f,d.shape,round(float(d.isna().mean().mean()),3),round(time.time()-t),'s',flush=True)
