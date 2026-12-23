"""Årstest af TabPFN-2 som tredje model. python tab.py <variant> <del 0-3>"""
import sys,time,warnings;warnings.filterwarnings('ignore')
import numpy as np,pandas as pd,torch,forecast as F
from tabpfn import TabPFNRegressor
from tabpfn.constants import ModelVersion
torch.set_num_threads(4)
V,part=sys.argv[1],int(sys.argv[2]);D=pd.Timedelta
prices,wx,ext,last=pd.read_pickle('cache/base.pkl');old=F.archived_forecasts(pd.Timestamp('2026-12-22',tz='UTC'),False)
price=prices.DK1.dropna();lvl,byh=F.levels(price,last);ctx=F.daily_context(price,prices.drop(columns='DK1'),wx[wx.index<=price.index[-1]],last,ext)
re=pd.concat([F.with_level(F.features(old[min(L+1,7)],price.index).assign(price=price),L,lvl,byh,ctx) for L in range(1,8)]).dropna(subset=F.BASE+['price'])
re['date']=pd.to_datetime(re.date);C=[c for c in F.BASE+[c for g in F.GROUPS.values() for c in g] if c in re and re[c].notna().mean()>.5]
re['hour']=re.hour.astype(int);re['blok']=re.hour//6
def fit(tr,te,n,half=None):
    age=(tr.date.max()-tr.date).dt.days;w=None if half is None else .5**(age/half)
    s=tr.sample(min(n,len(tr)),random_state=0,weights=w)
    m=TabPFNRegressor.create_default_for_version(ModelVersion.V2,device='cpu',n_estimators=1,random_state=0,ignore_pretraining_limits=True).fit(s[C].to_numpy('float32'),(s.price-s.level).to_numpy())
    p=m.predict(te[C].to_numpy('float32'),output_type='main',quantiles=[.1,.5,.9]);l=te.level.to_numpy()
    return pd.DataFrame({'date':te.date.values,'lead':te.lead.values,'hour':te.hour.values,'price':te.price.values,'m':p['median']+l,'mean':p['mean']+l,'q1':p['quantiles'][0]+l,'q9':p['quantiles'][2]+l},te.index)
CFG={'A':([],2000,None),'B':(['lead'],1000,None),'C':(['lead'],2000,None),'D':(['lead','blok'],1000,None),'E':(['lead'],2000,240)}
by,n,half=CFG[V];end=pd.Timestamp(last)-D(days=1);s0=end-pd.DateOffset(months=12);st=[s0]+list(pd.date_range(s0,end,freq='MS'))
out=[];print(len(C),'kolonner',flush=True)
for i,(a,b) in enumerate(zip(st,st[1:]+[end+D(days=1)])):
    if i%4!=part or a>=b:continue
    t0=time.time();te=re[(re.date>=a)&(re.date<b)&((re.date-s0).dt.days%3==0)];tr=re[re.date<a-D(days=1)]
    if not len(te):continue
    o=pd.concat([fit(tr[(tr[by]==np.atleast_1d(k)).all(axis=1)] if by else tr,g,n,half) for k,g in (te.groupby(by) if by else [(0,te)])]);out.append(o)
    print(V,a.date(),len(te),'MAE',round(float((o.m-o.price).abs().mean()*1.25),3),'sek',round(time.time()-t0),flush=True)
pd.concat(out).to_pickle(f'ud_{V}{part}.pkl')
