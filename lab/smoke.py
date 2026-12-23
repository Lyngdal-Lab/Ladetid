import time,os,numpy as np,torch
from tabpfn import TabPFNRegressor
from tabpfn.constants import ModelVersion
print('kerner',os.cpu_count(),torch.get_num_threads(),flush=True)
r=np.random.default_rng(0)
t=time.time();TabPFNRegressor.create_default_for_version(ModelVersion.V2,device='cpu',n_estimators=1,ignore_pretraining_limits=True).fit(r.normal(size=(50,5)),r.normal(size=50));print('hentet',round(time.time()-t),flush=True)
for n,k,e in((1000,45,1),(2000,45,1),(2000,45,4),(4000,45,1),(1000,100,1)):
    X=r.normal(size=(n,k));y=X[:,0]+r.normal(size=n)*.3;T=r.normal(size=(200,k));t=time.time()
    m=TabPFNRegressor.create_default_for_version(ModelVersion.V2,device='cpu',n_estimators=e,random_state=0,ignore_pretraining_limits=True).fit(X,y)
    p=m.predict(T,output_type='main',quantiles=[.1,.5,.9]);print(n,k,e,'sek',round(time.time()-t,1),'fejl',round(float(np.abs(p['median']-T[:,0]).mean()),3),flush=True)
