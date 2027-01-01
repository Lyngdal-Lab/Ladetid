const fs=require('fs'),{lav,soeg}=require('./soeg.js');const b=lav(fs.readFileSync(__dirname+'/../docs/biler.txt','utf8'));
const T=`tesla model 3|Tesla Model 3
model 3 tesla|Tesla Model 3
modle 3|Tesla Model 3
model3|Tesla Model 3
telsa y|Tesla Model Y
tesla modl y 2023|Tesla Model Y
enyak|Skoda Enyaq
skoda enjaq|Skoda Enyaq
enyaq skoda|Skoda Enyaq
skodaenyaq|Skoda Enyaq
scoda elrock|Skoda Elroq
elroq 85|Skoda Elroq
vw id4|Volkswagen ID.4
id.4|Volkswagen ID.4
id 4 vw|Volkswagen ID.4
folkevogn id3|Volkswagen ID.3
volksvagen id 3|Volkswagen ID.3
id3 neo|Volkswagen ID.3 Neo
id buzz|Volkswagen ID. Buzz
idbuz|Volkswagen ID. Buzz
e golf|Volkswagen e-Golf
egolf|Volkswagen e-Golf
e-up|Volkswagen e-up!
audi q4|Audi Q4 e-tron
q4 etron|Audi Q4 e-tron
etron 55|Audi e-tron
audi etron gt|Audi e-tron GT
merzedes eqa|Mercedes EQA
eqa 250|Mercedes EQA
mercedes eqb 300|Mercedes EQB
hundai kona|Hyundai Kona Electric
kona hyundai 64|Hyundai Kona Electric
ioniq5|Hyundai Ioniq 5
ionic 5|Hyundai Ioniq 5
iconiq 6|Hyundai Ioniq 6
kia ev6|Kia EV6
ev 3|Kia EV3
niro|Kia Niro EV
polstar 2|Polestar 2
polestar2|Polestar 2
toyota bz4x|Toyota bZ4X
bz4x|Toyota bZ4X
bz 4 x|Toyota bZ4X
toyota b4zx|Toyota bZ4X
cupra born|Cupra Born
born|Cupra Born
bmw ix1|BMW iX1
ix3|BMW iX3
i3 bmw|BMW i3
volvo xc40|Volvo XC40
xc 40|Volvo XC40
ex30|Volvo EX30
volvo ex 30 twin|Volvo EX30
mini cooper|Mini Cooper SE
mg4|MG MG4
mg zs|MG ZS EV
nissan leef|Nissan Leaf
leaf 40|Nissan Leaf
renualt zoe|Renault Zoe
zoé|Renault Zoe
renault 5|Renault 5 E-Tech
megan|Renault Megane E-Tech
peugeot 208|Peugeot e-208
pegeot e208|Peugeot e-208
e-2008|Peugeot e-2008
ford mustang|Ford Mustang Mach-E
mache|Ford Mustang Mach-E
mach e|Ford Mustang Mach-E
byd dolfin|BYD Dolphin
atto3|BYD Atto 3
xpeng g6|Xpeng G6
x-peng g9|Xpeng G9
porche taycan|Porsche Taycan
taycan|Porsche Taycan
jaguar ipace|Jaguar I-Pace
i-pace|Jaguar I-Pace
citroen c4|Citroën ë-C4
citron ec3|Citroën ë-C3
dacia spring|Dacia Spring
fiat 500|Fiat 500e
smart fortwo|Smart EQ fortwo
smart 1|Smart #1
opel corsa|Opel Corsa Electric
mokka|Opel Mokka Electric
min elbil er en tesla model s|Tesla Model S
model s 85|Tesla Model S
zeeker 7x|Zeekr 7X
suzuki vitara|Suzuki e Vitara
urban cruser|Toyota Urban Cruiser
epic skoda|Skoda Epiq
raval|Cupra Raval
cla 250|Mercedes CLA
inster|Hyundai Inster
ds 3|DS 3 E-Tense
i miev|Mitsubishi i-MiEV`.split('\n').map(x=>x.split('|'));
let ok=0,t0=Date.now();for(const [q,v] of T){const r=soeg(b,q);if(r[0]?.navn===v)ok++;else console.log('✗',q,'->',r.slice(0,3).map(x=>x.navn+' '+x.p.toFixed(1)).join(', ')||'intet','| ville have',v)}
console.log(ok,'af',T.length,'nr. 1,',((Date.now()-t0)/T.length).toFixed(1),'ms pr. søgning');if(ok<T.length)process.exitCode=1;
for(const q of ['xyz','volvo diesel','banan'])console.log(q,'->',soeg(b,q).map(x=>x.navn).join(', ')||'intet');
