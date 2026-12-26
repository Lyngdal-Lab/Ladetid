"""Ren ablation af kabel- og residual-features. Rører ikke forecast.py; kører kun på grenen lab.

KRAV FOR GO, skrevet før resultaterne kendes. Alle skal være opfyldt i både DK1 og DK2:
 1. MAE alle timer mindst 1 % bedre end basis          2. MAE i timer med begrænset Norgeskabel mindst 3 % bedre
 3. MAE og pinball i normale timer højst 0,5 % dårligere  4. RMSE og negative priser ikke dårligere
 5. Bedre end begge placeboer (samme features med kabeldata fra en forkert årstid)
Varianter: A basis | B +kapacitet og dansk residual load | C B + interaktioner | P1/P2 placebo af C (120/240 dages forskydning)"""
import sys,os,json,warnings;warnings.filterwarnings('ignore')
import numpy as np,pandas as pd,forecast as F
D=pd.Timedelta;A,V=sys.argv[1:3];prices,wx,ext,last=pd.read_pickle('base.pkl');price=prices[A].dropna();NO=1.632
old=F.archived_forecasts(pd.Timestamp('2026-12-22',tz='UTC'),False);gen=F.fetch_generation(False);w2,o2=F.add_generation(wx,old,gen[gen.index<'2025-12-14'])
lvl,byh=F.levels(price,last);ctx=F.daily_context(price,prices.drop(columns=A),w2[w2.index<=price.index[-1]],last,ext)
r=pd.concat([F.with_level(F.features(o2[min(L+1,7)],price.index).assign(price=price),L,lvl,byh,ctx) for L in range(1,8)]).dropna(subset=F.BASE+['price'])
r=F.lear_inputs(r,price).reset_index(names='t');r['date']=pd.to_datetime(r.date);r['ref']=r.date-pd.to_timedelta(r.lead,unit='D')
K=pd.read_csv('kap.csv.gz',parse_dates=['ref','date']);K['date']+=D(days={'P1':120,'P2':240}.get(V,0))
r=r.merge(K[['date','lead','cap_no2','cap_sum']],on=['date','lead'],how='left')
r['res_dk']=r.gen_load_dk-r.gen_wind_dk-r.gen_sun_dk;g=[r.lead,r.date];r['res_dk_day']=r.res_dk.groupby(g).transform('mean')
wd=r.gen_wind_dk.groupby(g).transform('mean');med=wd[r.date<'2025-12-14'].median();s=1-r.cap_no2/NO
r['plads_ud']=r.cap_sum+r.res_dk;r['plads_ind']=r.cap_sum-r.res_dk;r['lav_x']=s*(med-wd).clip(lower=0);r['hoj_x']=s*(wd-med).clip(lower=0);r['short']=s
B=['cap_no2','cap_sum','res_dk','res_dk_day'];I=['plads_ud','plads_ind','lav_x','hoj_x'];N={'A':[],'B':B}.get(V,B+I)
cfg={**F.DEFAULT,**json.load(open('docs/model.json'))[A]};cfg['groups']=list(dict.fromkeys(F.ALWAYS+cfg['groups']))
if N:F.GROUPS['ny']=N;cfg['groups']+=['ny'];F.LEAR=F.LEAR+N;F.FREE=F.FREE+N
print(A,V,'NaN i nye',round(float(r[N].isna().mean().max()),4) if N else 0,flush=True);end=pd.Timestamp(last);out=[]
for i in range(13):
    a=end-pd.DateOffset(months=12)+D(days=28*i);te=r[(r.date>=a)&(r.date<a+D(days=28))].reset_index(drop=True);tr=r[r.date<a-D(days=7)]
    n,q=F.combine(tr,tr,te,cfg,(None,.1,.9));e=(te.price-n)[te.lead==1].groupby(te.date[te.lead==1]).mean();adj=pd.Series(0.,te.index)
    for ref,h in te.groupby('ref'):adj[h.index]=F.carry_over(e[e.index<=ref],ref,h.lead).values
    out.append(te[['t','date','ref','lead','hour','level','price','res_day','res_dk','gen_wind_dk','short','lav_x','hoj_x']].assign(per=i,p=F.anchor(n+adj,te,price),q10=q[1],q90=q[2]))
    print(A,V,i,round((out[-1].p-te.price).abs().mean()*1.25,4),flush=True)
pd.concat(out).to_pickle(f'abl_{A}_{V}.pkl')
