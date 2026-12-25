import subprocess,sys,os,json
subprocess.run('git clone -q --depth 1 https://github.com/Lyngdal-Lab/Ladetid m && pip install -q -r m/requirements.txt || pip install -q pandas numpy scikit-learn holidays joblib',shell=True)
sys.path.insert(0,'m');import numpy as np,pandas as pd,forecast as F,warnings;warnings.filterwarnings('ignore')
D=pd.Timedelta;now=pd.Timestamp.now('UTC');P=F.fetch_prices();wx=F.fetch_weather(now);old=F.archived_forecasts(now,False);gen=F.fetch_generation(False);w,o=F.add_generation(wx,old,gen)
last=pd.Timestamp('2026-12-25');loc=lambda i:pd.to_datetime(i.tz_convert(F.TZ).date)
days=pd.date_range(F.HISTORY_START,last);ex=pd.DataFrame(index=days);ex=ex.join(F.fuel_table(days).drop(columns=['_gas','_co2']))
for A in('DK1','DK2'):
    fuld=P[A].dropna();pr=fuld[loc(fuld.index)<=last];cfg={**F.DEFAULT,**json.load(open('m/docs/model.json'))[A]};cfg['groups']=list(dict.fromkeys(F.ALWAYS+cfg['groups']))
    lvl,byh=F.levels(pr,last);ctx=F.daily_context(pr,P[loc(P.index)<=last],w[loc(w.index)<=last],last,ex)
    f=F.features(w,fuld.index).assign(price=fuld)
    mk=lambda f,L:F.with_level(f,L,lvl,byh,ctx)
    real=pd.concat([mk(F.features(o[min(L+1,7)],pr.index).assign(price=pr),L) for L in range(1,8)]).dropna(subset=F.BASE+['price'])
    tr=pd.concat([mk(f[pd.to_datetime(f.date)<=last],L) for L in range(1,9)]).dropna(subset=F.BASE+['price'])
    X=F.lear_inputs(mk(f[pd.to_datetime(f.date)==last+D(days=1)],1),pr);use={**cfg,'groups':[g for g in cfg['groups'] if X[F.GROUPS[g]].notna().mean().min()>.8]}
    lt=F.lear_inputs(real,pr);T=pd.concat([tr,real]);m=F.fit(T,use,(None,))[0];tree=pd.Series(m.predict(X[F.feats(use)]),X.index)+X.level;lear=F.lear(lt,X)
    k=1.25;print('SVAR',A,'rigtig',round(X.price.mean()*k,2),'træer',round(tree.mean()*k,2),'lear',round(lear.mean()*k,2),'niveau',round(X.level.mean()*k,2))
    c=['gen_wind_de','gen_wind_dk','gen_wind_nl','gen_wind_se','gen_sun_de','gen_load_de','gen_load_dk','res_day','res_rel','wind_sea','wind_land','wind_de','temp','ccgt','lvl_DE','lvl_NO2','lvl_SE4','hol','dow'];print('SVAR input',X[c].mean().round(2).to_dict())
    for n,ch in(('niveau 0.8',{'level':.8}),('uden helligdag',{'hol':0}),('tysk vind +10 GW',{'gen_wind_de':X.gen_wind_de+10,'res':X.res-10,'res_day':X.res_day-10,'res_rel':X.res_rel-10}),('mandag',{'dow':0,'hol':0})):
        Y=X.assign(**ch);print('SVAR hvis',n,round((m.predict(Y[F.feats(use)])+Y.level).mean()*k,2))
    g=real[real.lead==1].groupby('date')[['price','level','res_day','gen_wind_dk','gen_wind_de','gen_load_dk']].mean();x=X[['res_day','gen_wind_dk','gen_wind_de','gen_load_dk','level']].mean();sd=g[x.index].std()
    z=(((g[x.index]-x)/sd)**2)[['gen_wind_dk','gen_wind_de','gen_load_dk']].sum(axis=1).nsmallest(12).index;q=g.loc[z].copy();q['price']*=k;q['level']*=k
    ov=P.groupby(loc(P.index)).mean()*k
    print('SVAR lignende dage dansk/tysk vind',[(str(i)[:10],round(r.price,2),'niv',round(r.level,2),'DE',round(ov.DE.get(pd.Timestamp(i)),2),'dkv',round(r.gen_wind_dk,1),'dev',round(r.gen_wind_de,1)) for i,r in q.iterrows()])
