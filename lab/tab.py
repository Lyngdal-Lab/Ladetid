import sys;sys.path.insert(0,'.')
import forecast as F
a=F.fetch_generation(False);b=F.fetch_generation(True)
print('SVAR foer',a.index[-1],len(a),'efter',b.index[-1],len(b),'nan sidste 200 t',b.iloc[-200:].isna().sum().to_dict());o=(a-b).abs();print('SVAR stoerste aendring i gamle tal',o.max().round(2).to_dict());print('SVAR',b.tail(30).mean().round(1).to_dict())
# igen
