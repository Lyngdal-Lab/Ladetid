import pandas as pd,numpy as np
D=pd.Timedelta;S=pd.read_csv('facit.csv',index_col=0,parse_dates=True).ntc;rng=np.random.default_rng(0);pd.set_option('display.width',220)
def pin(y,q,a):return np.maximum(a*(y-q),(a-1)*(y-q))
for A in('DK1','DK2'):
    X={}
    for v in('A','B','C','P1','P2'):
        x=pd.read_pickle(f'abl_{A}_{v}.pkl').reset_index(drop=True);x['lo']=x['hi']=np.nan
        # interval: samme spredning som modellen, kalibreret på forrige periodes kendte fejl
        h=((x.q90-x.q10)/2).clip(lower=.03)
        for i in range(1,13):
            te=x.per==i;st=x[te].date.min();pr=(x.per==i-1)&(x.date<st-D(days=8))
            for L in range(1,8):
                a,b=pr&(x.lead.sub(L).abs()<=1),te&(x.lead==L);z=(x.price-x.p)[a]/h[a];x.loc[b,'lo']=x.p[b]+min(z.quantile(.1),0)*h[b];x.loc[b,'hi']=x.p[b]+max(z.quantile(.9),0)*h[b]
        X[v]=x
    b=X['A'];kn=X['B'].short.values
    # Hybrid: basis + lille lineær rettelse, kun når kablet er meldt begrænset. Lært af basis' egne fejl til og med skæringen
    d=b.copy();lim=X['C'].short>.25;Z=pd.DataFrame({'k':1.,'lav':X['C'].lav_x,'hoj':X['C'].hoj_x})
    for i in range(13):
        te=d.per==i;tr=lim&(d.date<d[te].date.min()-D(days=8))
        if d[tr].date.nunique()>=20:
            y=(d.price-d.p)[tr].clip(-.5,.5);z=Z[tr];w=np.linalg.solve(z.T@z+len(z)*.3*np.eye(3),z.T@y);m=te&lim;c=(Z[m]@w).clip(-.2,.2)
            for q in('p','lo','hi'):d.loc[m,q]+=c.values
    X['D']=d;y=b.price
    t=pd.to_datetime(b.t).dt.tz_convert('UTC').dt.tz_localize(None);ntc=t.map(S);bg=ntc<.75*1.632;wd=b.gen_wind_dk.groupby([b.lead,b.date]).transform('mean');q1,q3=wd.quantile([.33,.67])
    R={'alle':y.notna(),'normal':~bg,'begrænset':bg,'begr+lav vind':bg&(wd<q1),'begr+høj vind':bg&(wd>q3),'negativ pris':y<0}
    print('\n==',A,{k:int(b[m].date.nunique()) for k,m in R.items()},'dage')
    e={v:(x.p-y) for v,x in X.items()};P={v:(pin(y,x.lo,.1)+pin(y,x.p,.5)+pin(y,x.hi,.9))/3 for v,x in X.items()}
    print('basis MAE øre',{k:round(e['A'][m].abs().mean()*125,1) for k,m in R.items()},'RMSE',{k:round((e['A'][m]**2).mean()**.5*125,1) for k,m in R.items()},'bias',{k:round(e['A'][m].mean()*125,1) for k,m in R.items()})
    for v in('B','C','D','P1','P2'):
        o={}
        for k,m in R.items():
            g=lambda f:round((1-f(v,m)/f('A',m))*100,1)
            o[k]=[g(lambda v,m:e[v][m].abs().mean()),g(lambda v,m:(e[v][m]**2).mean()**.5),g(lambda v,m:P[v][m&(b.per>0)].mean())]
        df=(e['A'].abs()-e[v].abs())*125;ci={}
        for k in('alle','begrænset'):
            wk=pd.DataFrame({'d':df[R[k]],'w':(b.date[R[k]]-pd.Timestamp('2025-12-22')).dt.days//7}).groupby('w').d.agg(['sum','count']).values
            bs=[(lambda s:s[:,0].sum()/s[:,1].sum())(wk[rng.integers(0,len(wk),len(wk))]) for _ in range(2000)];ba=e['A'][R[k]].abs().mean()*125;ci[k]=[round(c/ba*100,1) for c in np.percentile(bs,[2.5,97.5])]
        neg=X[v].p<0;print(f'{v:3s} [MAE,RMSE,pinball] %',o,'| 95%-interval MAE',ci,'| perioder bedre',int((df.groupby(b.per).mean()>0).sum()),'/13 | dækning',round(((y>=X[v].lo)&(y<=X[v].hi))[b.per>0].mean(),3))
    print('negative: fundet/udråbt',{v:(round((x.p<0)[y<0].mean(),2),round((y<0)[x.p<0].mean(),2)) for v,x in X.items()},'dækning basis',round(((y>=b.lo)&(y<=b.hi))[b.per>0].mean(),3))
    print('MAE % pr dag frem',{v:[round((1-e[v][b.lead==L].abs().mean()/e['A'][b.lead==L].abs().mean())*100,1) for L in range(1,8)] for v in('B','C','D')})
