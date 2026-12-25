import requests,urllib.parse,time,collections
Z='1550 2100 2600 2791 3000 3200 3400 3600 3700 4000 4100 4180 4200 4220 4293 4300 4400 4450 4500 4534 4573 4600 4640 4690 4700 4720 4760 4780 4800 4850 4900 4970 5000 5270 5300 5400 5450 5500 5550 5600 5610 5672 5700 5750 5800 5881 5900 5932 5960 5970 6000 6070 6100 6200 6270 6300 6330 6400 6470 6500 6600 6630 6650 6670 6700 6720 6740 6760 6780 6792 6800 6818 6823 6830 6840 6857 6862 6870 6880 6893 6900 6920 6933 6940 6950 6960 6971 6990 7000 7080 7100 7120 7140 7160 7190 7200 7250 7260 7300 7323 7330 7400 7430 7441 7442 7451 7470 7480 7490 7500 7540 7550 7560 7570 7600 7620 7650 7660 7673 7680 7700 7730 7741 7752 7755 7760 7770 7790 7800 7830 7840 7850 7870 7884 7900 7950 7970 7980 7990 8000 8210 8220 8260 8300 8305 8340 8355 8362 8370 8400 8410 8420 8444 8450 8464 8500 8530 8543 8550 8570 8585 8600 8620 8643 8653 8654 8660 8670 8680 8700 8721 8722 8732 8740 8752 8762 8765 8766 8781 8783 8800 8830 8840 8850 8860 8870 8881 8900 8940 8950 8961 8970 8983 9000 9220 9240 9260 9293 9300 9320 9330 9352 9370 9380 9400 9430 9440 9460 9480 9490 9500 9510 9520 9530 9550 9560 9574 9600 9610 9620 9631 9640 9670 9681 9690 9700 9740 9750 9760 9800 9830 9850 9870 9881 9900 9940 9970 9981 9990'.split()
F=collections.defaultdict(list);miss=[]
for z in Z:
    ok=0
    for g in('Vestergade 1','Skolevej 1','Kirkevej 1','Nørregade 1','Østergade 2','Møllevej 1'):
        try:
            r=requests.get('https://api.elnet.greenpowerdenmark.dk/api/supplierlookup/'+urllib.parse.quote(f'{g} {z}'),headers={'User-Agent':'Ladetid (privat elprisprognose, github.com/Lyngdal-Lab/Ladetid)'},timeout=30)
            time.sleep(.6)
            j=r.json() if r.ok and r.text.strip() else None
        except Exception as e:j=None
        if j and j.get('name'):F[(str(j.get('def')),j['name'])].append(z);ok=1;break
    if not ok:miss.append(z)
r=requests.get('https://api.elnet.greenpowerdenmark.dk/api/supplierlookup/'+urllib.parse.quote('Findesikkevej 99 8660'),timeout=30);print('SVAR ukendt',r.status_code,repr(r.text[:200]))
r=requests.get('https://api.elnet.greenpowerdenmark.dk/api/supplierlookup/'+urllib.parse.quote('Adelgade 9999 8660'),timeout=30);print('SVAR ukendt nr',r.status_code,repr(r.text[:200]))
for k,v in sorted(F.items()):print('SVAR',k,len(v),v[:7])
print('SVAR ingen',miss)
