import requests,json
def g(n,u,p=None,k=1500):
    try:
        r=requests.get(u,params=p,timeout=60);print('SVAR',n,r.status_code,r.text[:k].replace('\n',' '))
    except Exception as e:print('SVAR',n,'fejl',repr(e)[:200])
E='https://api.energidataservice.dk/dataset/'
g('vindprognose',E+'Forecasts_Hour',{'start':'2026-12-26','end':'2026-12-27','filter':'{"PriceArea":["DK1"]}','limit':0,'columns':'HourDK,ForecastType,ForecastDayAhead,ForecastCurrent'},6000)
for n in('maxNetPos','shadowPrices','maxExchanges','referenceNetPosition','netPos','priceSpread','scheduledExchanges','congestionIncome','lta'):
    g('jao '+n,f'https://publicationtool.jao.eu/nordic/api/data/{n}',{'FromUtc':'2026-12-26T10:00:00.000Z','ToUtc':'2026-12-26T11:00:00.000Z','Filter':'{}','Skip':0,'Take':8},1300)
for b in('DK','DE'):g('ec cb '+b,'https://api.energy-charts.info/cbet',{'country':b.lower(),'start':'2026-12-26','end':'2026-12-26'},1500)
