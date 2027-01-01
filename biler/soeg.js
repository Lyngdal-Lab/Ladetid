// Søgning i billisten. Tåler stavefejl, omvendt rækkefølge, sammenskrevne ord og halve ord.
const SYN={vw:'volkswagen',folkevogn:'volkswagen',folkevognen:'volkswagen',merc:'mercedes',mb:'mercedes',benz:'mercedes',bimmer:'bmw',ssangyong:'kgm'};
const FYLD=new Set('bil bilen elbil elbilen min en et den ny nye gammel med og fra til kwh batteri electric electrisk el elektrisk årgang aargang model- edition'.split(' '));
const TOP=['Tesla Model Y','Volkswagen ID.4','Skoda Enyaq','Tesla Model 3','Volkswagen ID.3','Audi Q4 e-tron','Skoda Elroq','Mercedes EQA','Cupra Born','Toyota bZ4X','Hyundai Kona Electric','Polestar 2','Mercedes EQB','Volkswagen ID. Buzz','BMW iX3','Volvo XC40','Volkswagen ID.5','Volkswagen ID.7','Mini Cooper SE','BMW iX1'];
// "ID.4" -> id 4, "Škoda" -> skoda, "e-208" -> e 208
const del=s=>(s.toLowerCase().replace(/æ/g,'ae').replace(/ø/g,'o').replace(/å/g,'aa').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/(\d),(\d)/g,'$1.$2').match(/\d+\.\d+|[a-z]+|\d+/g)||[]);
// Antal tastefejl mellem to ord. To ombyttede bogstaver tæller som én. Et halvt ord måles mod begyndelsen
function fejl(a,b,halv){let p2=null,p=[...Array(b.length+1).keys()];for(let i=1;i<=a.length;i++){const r=[i];for(let j=1;j<=b.length;j++){r[j]=Math.min(p[j]+1,r[j-1]+1,p[j-1]+(a[i-1]!==b[j-1]));if(i>1&&j>1&&a[i-1]===b[j-2]&&a[i-2]===b[j-1])r[j]=Math.min(r[j],p2[j-2]+1)}p2=p;p=r}return halv?Math.min(...p):p[b.length]}
function ens(q,w){ // 0-1: hvor godt passer ordet?
  if(q===w)return 1;
  if(/\d/.test(q)||/\d/.test(w))return /^\d/.test(w)&&w.startsWith(q)&&w.length-q.length<=(q.length>1?2:0)?.7:0;
  if(w.startsWith(q))return q.length>1?.82+.15*q.length/w.length:.5;
  if(q.length<4||w.length<4)return 0;
  const lov=q.length>=8?3:q.length>=6?2:1,hel=fejl(q,w);
  if(hel<=lov)return .8-.13*hel;
  const h=q.length<w.length?fejl(q,w,true):9;
  return h<=Math.min(lov,2)-(q.length<6?0:0)&&q[0]===w[0]?.62-.13*h:0;
}
function lav(tekst){
  return tekst.split('\n').filter(l=>l&&l[0]!=='#').map(l=>{const [m,model,u,aar,k,a]=l.split('|');const [f,t]=aar.split('-');
    const o=[];for(const [s,v] of [[m,3],[model,4],[u,1.6],[a||'',1.2],[k,1]])for(const w of del(s))o.push([w,v]);
    return {m,model,u,aar,k:+k,f:+f,t:t===''?9999:+(t||f),o,top:TOP.indexOf(m+' '+model)}});
}
function soeg(biler,tekst){
  const kendt=soeg.k&&soeg.b===biler?soeg.k:(soeg.b=biler,soeg.k=[...new Set(biler.flatMap(b=>b.o.map(x=>x[0])))].filter(w=>/^[a-z]{2,}$/.test(w)));
  let q=del(tekst).flatMap(w=>SYN[w]||[w]).filter(w=>!FYLD.has(w));
  // "skodaenyaq" -> skoda enyaq
  q=q.flatMap(w=>{if(!/^[a-z]{5,}$/.test(w)||kendt.some(k=>ens(w,k)>.5))return [w];for(let i=2;i<w.length-1;i++){const a=w.slice(0,i),b=w.slice(i);if((SYN[a]||kendt.includes(a))&&kendt.some(k=>k.startsWith(b)||ens(b,k)>.5))return [SYN[a]||a,b]}return [w]});
  if(!q.length)return [];
  const aar=q.filter(w=>/^20[012]\d$/.test(w)&&+w>=2008&&+w<=2027).map(Number);
  const ud=[];
  for(const b of biler){
    let p=0,ramt=0,mangler=0,brugt=new Set;
    for(const w of q){
      const y=+w;let best=0,hv=0,bi=-1;
      b.o.forEach(([x,v],i)=>{if(brugt.has(i))return;const e=ens(w,x);if(e*v>best*hv){best=e;hv=v;bi=i}});
      if(best){p+=best*hv;ramt++;brugt.add(bi)}
      else if(aar.includes(y)){if(y>=b.f&&y<=b.t){p+=1.5;ramt++}else{p-=3}}
      else mangler++;
    }
    if(!ramt||mangler>ramt-(q.length>1?1:0)||(q.length===1&&mangler))continue;
    p-=mangler*2.5;
    // Ord i modelnavnet, der ikke er nævnt, trækker lidt ned, så "ID.3" kommer før "ID.3 Neo"
    const rest=b.o.filter(([x,v],i)=>v===4&&!brugt.has(i)).length;p-=rest*.3;
    if(b.top>=0)p+=.6-.02*b.top;
    ud.push([p,b]);
  }
  ud.sort((a,b)=>b[0]-a[0]);
  const g=new Map;for(const [p,b] of ud){if(p<ud[0][0]*.55)break;const n=b.m+' '+b.model;if(!g.has(n))g.set(n,{navn:n,m:b.m,model:b.model,p,valg:[]});g.get(n).valg.push({...b,p})}
  const r=[...g.values()].slice(0,8);
  for(const x of r){const b=x.valg[0].p;x.valg=x.valg.map(v=>({...v,traf:v.p>b-.3})).sort((a,c)=>a.f-c.f||a.k-c.k)}
  return r;
}
if(typeof module!=='undefined')module.exports={lav,soeg};
