import subprocess,sys,json
subprocess.run('git clone -q --depth 1 https://github.com/Lyngdal-Lab/Ladetid m',shell=True)
sys.path.insert(0,'m');import numpy as np,pandas as pd,forecast as F,warnings;warnings.filterwarnings('ignore')
D=pd.Timedelta;now=pd.Timestamp.now('UTC');P=F.fetch_prices();wx=F.fetch_weather(now);old=F.archived_forecasts(now,False);gen=F.fetch_generation(False);w,o=F.add_generation(wx,old,gen)
from sklearn.ensemble import HistGradientBoostingRegressor as HGB
days=pd.date_range(F.HISTORY_START,'2026-12-26');ex=pd.DataFrame(index=days).join(F.fuel_table(days).drop(columns=['_gas','_co2']));loc=lambda i:pd.to_datetime(i.tz_convert(F.TZ).date)
print('SVAR gas pr. md',(ex.ccgt.groupby(pd.Grouper(freq='MS')).mean()).round(2).tolist()[-14:],ex.ccgt.tail(12).round(2).tolist())
for A in('DK1','DK2'):
  fuld=P[A].dropna()
  for last,til in(('2026-12-25',1),('2026-12-26',5),('2026-09-18',2)):
    last=pd.Timestamp(last);pr=fuld[loc(fuld.index)<=last];lvl,byh=F.levels(pr,last);ctx=F.daily_context(pr,P[loc(P.index)<=last],w[loc(w.index)<=last],last,ex)
    real=pd.concat([F.with_level(F.features(o[min(L+1,7)],pr.index).assign(price=pr),L,lvl,byh,ctx) for L in range(1,8)]).dropna(subset=F.BASE+['price'])
    idx=pd.date_range(pd.Timestamp(last+D(days=1)).tz_localize(F.TZ).tz_convert('UTC'),periods=24*til,freq='1h');f=F.features(w,idx)
    X=pd.concat([F.with_level(f[pd.to_datetime(f.date)==last+D(days=L)],L,lvl,byh,ctx) for L in range(1,til+1)])
    V0=[c for c in F.FREE if c in X and X[c].notna().mean()>.8];V1=[c for c in V0 if c not in('ccgt','ccgt_d','doy_sin','doy_cos')];Va=V1+['ccgt','ccgt_d'] if 'ccgt' in V0 else V1;Vd=[c for c in V0 if 'ccgt' not in c]
    age=(pd.to_datetime(real.date).max()-pd.to_datetime(real.date)).dt.days;res=X[['res_day']].copy()
    for n,c in(('med gas+årstid',V0),('uden',V1),('kun gas',Va),('kun årstid',Vd)):
        res[n]=HGB(loss='absolute_error',max_iter=250,learning_rate=.06,max_leaf_nodes=24,min_samples_leaf=40,l2_regularization=1.,random_state=0).fit(real[c],real.price,sample_weight=.5**(age/365)).predict(X[c])*1.25
    res['rigtig']=fuld.reindex(X.index)*1.25;res['niveau']=X.level*1.25
    print('SVAR',A,'set fra',str(last)[:10],'\nSVAR '+res.groupby(X.date).mean().round(2).to_string().replace('\n','\nSVAR '),flush=True)
