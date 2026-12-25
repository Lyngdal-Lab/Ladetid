import requests,time
U='https://previous-runs-api.open-meteo.com/v1/forecast'
for m in('best_match','ecmwf_ifs025','icon_seamless','icon_eu','gfs_seamless','gfs_global','meteofrance_seamless','ukmo_seamless','gem_seamless','dmi_seamless'):
    for d in('2024-04-10','2025-06-10','2026-12-10'):
        v=[f'{x}_previous_day{k}' for x in('wind_speed_100m','wind_speed_120m','wind_speed_10m','shortwave_radiation') for k in(1,4,7)]
        r=requests.get(U,params={'latitude':54.2,'longitude':9.5,'hourly':','.join(v),'models':m,'wind_speed_unit':'ms','start_date':d,'end_date':d},headers={'User-Agent':'Ladetid (privat elprisprognose, github.com/Lyngdal-Lab/Ladetid)'},timeout=60)
        if r.ok:h=r.json()['hourly'];print('SVAR',m,d,{k.replace('_previous_day','/').replace('wind_speed_','v').replace('shortwave_radiation','sol'):sum(x is not None for x in h[k]) for k in v},flush=True)
        else:print('SVAR',m,d,r.status_code,r.text[:120],flush=True)
        time.sleep(1)
