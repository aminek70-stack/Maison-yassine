/* Synthetic fixture only. No network requests. */
(function(){
 const staff=location.pathname.includes('siham');
 const ownerProfile={id:'00000000-0000-4000-8000-000000000011',nom:'Amine test',email:'amine@example.invalid',role:'admin',actif:true};
 const staffProfile={id:'00000000-0000-4000-8000-000000000012',nom:'Siham test',email:'siham@example.invalid',role:'employe',actif:true};
 const profile=staff?staffProfile:ownerProfile;
 const A='00000000-0000-4000-8000-000000000021',B='00000000-0000-4000-8000-000000000022',F='00000000-0000-4000-8000-000000000031';
 const safe=a=>Object.fromEntries(Object.entries(a).filter(([k])=>!['prix_achat','cmup','cout_achat','valeur_stock_pa','mot_de_passe'].includes(k)));
 const data={
  articles:[{id:A,ref:'NAG-TEST',nom:'Ensemble bébé (fictif)',categorie:'Bébé Garçon',prix_achat:65,cmup:65,cout_achat:65,prix_vente:100,stock:10,pv1:100,pv2:95,pv3:95,pv4:100,unite:'pcs',archived:false},{id:B,ref:'GIR-TEST',nom:'Pyjama fille (fictif)',categorie:'Fille',prix_achat:80,cmup:80,cout_achat:80,prix_vente:140,stock:2,pv1:140,pv2:130,pv3:130,pv4:140,unite:'pcs',archived:false}],
  factures:[{id:F,numero:'TKT-TEST',client_nom:'Client fictif',client_tel:'0000000000',client_adresse:'Adresse fictive',ville_livraison:'Test',total_ht:100,total_tva:0,total_ttc:100,created_at:new Date().toISOString(),statut:'Payée',livraison_statut:'A ramasser',transporteur:'TEST',declaration:'X',exclu_calcul:false,remise_pourcentage:0,remise_montant:0,mode_paiement:'surplace',port:'Payé',employe_id:profile.id}],
  facture_lignes:[{id:'line-1',facture_id:F,article_id:A,quantite:1,prix_unitaire:100,total_ht:100,remise:0}],
  fournisseurs:[{id:'supplier-1',nom:'Fournisseur fictif',tel:'',email:'',adresse:''}],employes:staff?[staffProfile]:[ownerProfile,staffProfile],
  mouvements_stock:[{id:'move-test',article_id:A,type:'entree',quantite:10,motif:'Test',employe_id:profile.id,created_at:new Date().toISOString()}],
  charges:staff?[]:[{id:'charge-test',libelle:'Charge fictive',montant:200,categorie:'Autre',date:new Date().toISOString().slice(0,10)}],
  consignations:[],consignation_lignes:[],consignation_paiements:[],consignataires:[]
 };
 function builder(table,opts={}){
  let col='*',filters=[],slice=null,limit=null,one=false,op='read',payload;
  let q={select(c='*'){col=c;return q},eq(k,v){filters.push(x=>x[k]===v);return q},in(k,v){filters.push(x=>v.includes(x[k]));return q},order(){return q},range(a,b){slice=[a,b+1];return q},limit(n){limit=n;return q},single(){one=true;return q},maybeSingle(){one=true;return q},insert(p){op='insert';payload=p;return q},update(p){op='update';payload=p;return q},delete(){op='delete';return q},
   then(resolve,reject){let all=(data[table]||[]),rows=all.filter(x=>filters.every(f=>f(x))); if(op!=='read')return Promise.resolve({data:null,error:{message:'Synthetic fixture write disabled'}}).then(resolve,reject);if(slice)rows=rows.slice(...slice);if(limit!=null)rows=rows.slice(0,limit);if(staff)rows=rows.map(safe);if(col!=='*')rows=rows.map(x=>Object.fromEntries(col.split(',').map(k=>[k,x[k]])));return Promise.resolve({data:one?rows[0]||null:rows,error:null}).then(resolve,reject)}
  };return q;
 }
 const raw={from:builder,rpc(name,args){if(name==='my_employee_profile')return Promise.resolve({data:[profile],error:null});if(name==='my_owner_articles')return builder('articles');if(name==='my_owner_consignations')return builder('consignations');if(name==='my_owner_consignation_lignes')return builder('consignation_lignes');return Promise.resolve({data:null,error:{message:'Synthetic RPC write disabled'}})},auth:{getUser:async()=>({data:{user:{id:'synthetic-auth'}},error:null}),signOut:async()=>({error:null}),signInWithPassword:async()=>({error:null})},functions:{invoke:async()=>({data:null,error:{message:'Synthetic write disabled'}})}};
 window.supabase={createClient:()=>raw};
})();
