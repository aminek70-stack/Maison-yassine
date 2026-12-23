import {PGlite} from '@electric-sql/pglite';import fs from 'node:fs/promises';import assert from 'node:assert/strict';
const db=new PGlite();await db.waitReady;
const uu=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');const S=uu(1),E=uu(2),P1=uu(3),P2=uu(4);
const q=(s,p=[])=>db.query(s,p), rows=async(s,p=[])=>(await q(s,p)).rows;
async function as(role,sub=''){await db.exec('reset role');await q("select set_config('request.jwt.claim.sub',$1,false)",[sub]);await db.exec('set role '+role)}
const inv=(numero='T-NEW')=>({numero,client_nom:'Fictif',client_tel:'0000000000',client_adresse:'Adresse fictive',ville_livraison:'Test',transporteur:'Transport fictif',declaration:'TEST',remise_pourcentage:10,remise_montant:15,total_ht:135,total_tva:20,total_ttc:155,statut:'Payée',livraison_statut:'A ramasser',mode_paiement:'avance',paiement_type:'Virement',date_paiement:'2026-12-23',paiement_ref:'TEST-PAY',created_at:'2026-12-23T12:00:00.000Z',port:'Payé'});
const lines=[{article_id:P1,quantite:2,prix_unitaire:50,remise:0,total_ht:100},{article_id:P2,quantite:1,prix_unitaire:50,remise:0,total_ht:50}];
const create=async(i,l=lines)=>(await rows('select public.my_create_ticket_v2($1::jsonb,$2::jsonb) r',[JSON.stringify(i),JSON.stringify(l)]))[0].r;
const reject=async(fn,code='22023')=>{try{await fn();assert.fail('accepted invalid operation')}catch(e){assert.equal(e.code,code,e.message)}};
let count=0;const pass=s=>{count++;console.log('PASS',s)};
try{
 for(const f of ['fixture-schema.sql','policy-lab.sql','client-integration.sql','ticket-transaction.sql'])await db.exec(await fs.readFile(new URL(f,import.meta.url),'utf8'));
 await q('insert into auth.users(id) values($1)',[S]);await q("insert into public.employes(id,nom,email,role,actif,auth_user_id) values($1,'Staff Test','staff@example.invalid','employe',true,$2)",[E,S]);
 await q("insert into public.articles(id,ref,nom,stock,prix_achat,cmup,prix_vente) values ($1,'TEST-1','Fictif 1',10,30,30,50),($2,'TEST-2','Fictif 2',4,40,40,50)",[P1,P2]);
 await as('authenticated',S);const data=await create(inv());assert.equal(Number(data.facture.total_ttc),155);assert.equal(data.facture.paiement_ref,'TEST-PAY');assert.equal(data.facture.port,'Payé');assert.equal(data.facture.transporteur,'Transport fictif');assert.equal(data.facture.employe_id,E);assert.equal(data.lignes.length,2);assert.equal(data.stocks.find(x=>x.id===P1).stock,8);assert.equal(data.stocks.find(x=>x.id===P2).stock,3);assert.equal(data.mouvements.length,2);assert(!('prix_achat' in data.stocks[0]));pass('complete legacy create-ticket metadata, expanded pack, discount, transport, payment and atomic stock');
 await reject(()=>create({...inv('T-BAD'),total_ttc:999}));pass('inconsistent ticket totals blocked');
 await reject(()=>create(inv('T-FAIL'),[{...lines[0],quantite:20,prix_unitaire:5}]));assert.equal((await rows("select id from public.factures where numero='T-FAIL'")).length,0);assert.equal((await rows('select stock from public.articles where id=$1',[P1]))[0].stock,8);pass('insufficient inventory prevents the entire invoice and stock change');
 await db.exec("reset role; create function my_security.fail_v2_lab() returns trigger language plpgsql as $$ begin if new.motif='Ticket T-ROLL' then raise exception 'synthetic failure';end if;return new;end $$;create trigger fail_v2 before insert on public.mouvements_stock for each row execute function my_security.fail_v2_lab();");
 await as('authenticated',S);await reject(()=>create(inv('T-ROLL')),'P0001');assert.equal((await rows("select id from public.factures where numero='T-ROLL'")).length,0);assert.equal((await rows('select stock from public.articles where id=$1',[P1]))[0].stock,8);assert.equal((await rows('select id from public.facture_lignes')).length,2);pass('forced error after invoice insert rolls back invoice, lines and stock');
 await as('anon');await reject(()=>create(inv('T-DENIED')),'42501');pass('anonymous creation denied');
 console.log(JSON.stringify({passed:count,failed:0}));
}finally{await db.close()}
