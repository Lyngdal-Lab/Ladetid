import requests,json,re
U='https://api.energidataservice.dk/dataset/DatahubPricelist'
G=set("5790000705184 5790000610099 5790000836239 5790001100520 5790000392551 5790001090166 5790000610839 5790000704842 5790000683345 5790001090111 5790001089023 5790001089030 5790000611003 5790002502699 5790000395620 5790000681358 5790000610877 5790000681327 5790000705689 5790000836727 5790001095444 5790000392261 5790000706686 5790000706419 5790001088217 5790000610976 5790001089375".split())
r=requests.get(U,params={'limit':0,'start':'2026-01-01','filter':json.dumps({'ChargeType':['D03']}),'columns':'ChargeOwner,GLN_Number,ChargeTypeCode,Note,ValidFrom,ValidTo,Price1,Price13,Price18'},timeout=300)
R=r.json()['records'];print('SVAR antal',len(R))
for x in sorted(R,key=lambda x:(x['ChargeOwner'] or '',x['ChargeTypeCode'],x['ValidFrom'])):
    if str(x['GLN_Number']) in G or (x['ValidTo'] and x['ValidTo']<'2026-12-26'):continue
    if re.search('elinord|kimbrer|l.s.|grindsted|forsyning|aal|midt|tarm|sunds',(x['ChargeOwner'] or ''),re.I) and re.search(r' C|C ',x['Note'] or ''):print('SVAR',[x[k] for k in('ChargeOwner','GLN_Number','ChargeTypeCode','Note','ValidFrom','Price1','Price13','Price18')])
print('SVAR ejere',sorted({(x['ChargeOwner'],str(x['GLN_Number'])) for x in R if str(x['GLN_Number']) not in G and not(x['ValidTo'] and x['ValidTo']<'2026-12-26')}))
