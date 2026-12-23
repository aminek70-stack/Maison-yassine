import fs from 'node:fs';import vm from 'node:vm';import assert from 'node:assert/strict';
const names=['compteCA','totalCAFacturesMois','actifFinancier','encaisse','totalEncaisseMois','isCredit','creanceActive','facMontant'];
const month=(m)=>m===10?'November':'December';
const before=[{id:'test',numero:'NOV-TEST',total_ht:300,total_ttc:300,created_at:'2026-11-18T12:00:00Z',mode_paiement:'credit',statut:'En attente'}];
const after=[{...before[0],statut:'Payée',paiement_type:'Espèces',date_paiement:'2026-12-23'}];
const cases=process.argv[2]?['before','after'].map(x=>JSON.parse(fs.readFileSync(process.argv[2]+'-'+x+'.json','utf8'))):[before,after];
for(const name of ['app.html','siham.html']){
 const src=fs.readFileSync(new URL('../../'+name,import.meta.url),'utf8');
 const extract=n=>{const start=src.indexOf('function '+n+'(');assert(start>=0,n);const s=src.slice(start);const one=s.indexOf('\n');const line=s.slice(0,one);return line.trim().endsWith('}')?line:s.slice(0,s.indexOf('\n}')+2)};
 const core=names.map(extract).join('\n');
 for(const [i,rows] of cases.entries()){
  const c=vm.createContext({rows});
  const result=Array.from(vm.runInContext(core+`\n[totalCAFacturesMois(rows,10,2026),totalCAFacturesMois(rows,11,2026),totalEncaisseMois(rows,10,2026),totalEncaisseMois(rows,11,2026),rows.filter(creanceActive).reduce((s,f)=>s+facMontant(f),0)]`,c));
  assert.deepEqual(result,i===0?[300,0,0,0,300]:[300,0,0,300,0]);
  console.log('PASS',name,i===0?'avant règlement':'après règlement',JSON.stringify(result));
 }
}
