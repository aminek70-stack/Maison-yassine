import fs from 'node:fs';import vm from 'node:vm';import assert from 'node:assert/strict';
const names=['facMontant','isTransp','isCredit','compteCA','actifFinancier','encaisse','creanceActive','chezTransporteur','totalEncaisseMois','aRamasser','recusListe'];
const f=(n,ht,mode,status,type=null,fee=0,shipping='Ramassée',excluded=false)=>({id:n,numero:n,total_ht:ht,total_tva:fee,total_ttc:ht+fee,mode_paiement:mode,statut:status,paiement_type:type,livraison_statut:shipping,exclu_calcul:excluded,created_at:'2026-12-23T12:00:00Z',date_paiement:'2026-12-23'});
const stages={
 before:[f('cash',100,'surplace','Payée','Espèces'),f('bank',150,'avance','Payée','Virement'),f('credit',200,'credit','En attente'),f('carrier',250,'transporteur','En attente',null,20),f('delete',80,'surplace','Payée','Espèces'),f('cancel',70,'credit','En attente')],
 after:[f('cash',120,'surplace','Payée','Espèces'),f('bank',150,'avance','Payée','Virement'),f('credit',200,'credit','En attente'),f('carrier',250,'transporteur','En attente',null,20),f('cancel',70,'credit','Annulée')],
 paid:[f('cash',120,'surplace','Payée','Espèces'),f('bank',150,'avance','Payée','Virement'),f('credit',200,'credit','Payée','Espèces'),f('carrier',250,'transporteur','Payée','Virement',20),f('cancel',70,'credit','Annulée')],
 cleanup:[f('cash',120,'surplace','Annulée','Espèces'),f('bank',150,'avance','Annulée','Virement'),f('credit',200,'credit','Annulée','Espèces'),f('carrier',250,'transporteur','Annulée','Virement',20),f('cancel',70,'credit','Annulée')]
};
const expected={before:[580,330,270,270,150,180],after:[520,270,200,270,150,120],paid:[720,720,0,0,420,320],cleanup:[0,0,0,0,0,0]};
for(const name of ['app.html','siham.html']){
 const src=fs.readFileSync(new URL('../../'+name,import.meta.url),'utf8');
 const extract=n=>{const start=src.indexOf('function '+n+'(');assert(start>=0,n);const s=src.slice(start);const one=s.indexOf('\n');const line=s.slice(0,one);return line.trim().endsWith('}')?line:s.slice(0,s.indexOf('\n}')+2)};
 const core=names.map(extract).join('\n');
 const tally=rows=>{const c=vm.createContext({state:{factures:rows}});const result=vm.runInContext(core+`\n[ state.factures.filter(compteCA).reduce((s,f)=>s+Number(f.total_ht),0),totalEncaisseMois(state.factures,11,2026),state.factures.filter(creanceActive).reduce((s,f)=>s+facMontant(f),0),state.factures.filter(chezTransporteur).reduce((s,f)=>s+facMontant(f),0),recusListe('banque').reduce((s,f)=>s+facMontant(f),0),recusListe('caisse').reduce((s,f)=>s+facMontant(f),0)]`,c);return Array.from(result)}
 for(const [stage,rows] of Object.entries(stages)){
  const actual=process.argv[2]?JSON.parse(fs.readFileSync(process.argv[2]+'-'+stage+'.json','utf8')):rows;
  assert.deepEqual(tally(actual),expected[stage],name+' '+stage);
  console.log('PASS',name,stage,JSON.stringify(tally(actual)));
 }
 const excluded=[f('excluded-paid',80,'surplace','Payée','Espèces',0,'Ramassée',true),f('excluded-credit',100,'credit','En attente',null,0,'Ramassée',true),f('excluded-carrier',70,'transporteur','En attente',null,0,'Ramassée',true)];
 assert.deepEqual(tally(excluded),[0,0,0,0,0,0]); console.log('PASS',name,'excluded tickets');
 const pickup=f('pickup',60,'transporteur','En attente',null,0,'A ramasser'); const lost={...f('lost',80,'transporteur','En attente'),transporteur_probleme:'Perdu'};
 assert.deepEqual(tally([pickup,lost]),[60,0,0,0,0,0]); console.log('PASS',name,'pickup and lost parcel distinction');
}
