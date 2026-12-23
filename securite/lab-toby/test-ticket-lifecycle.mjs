import {PGlite} from '@electric-sql/pglite';import fs from 'node:fs/promises';import assert from 'node:assert/strict';
const db=new PGlite();await db.waitReady;
const uu=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');const S=uu(1),E=uu(2),P1=uu(3),P2=uu(4);
const q=(s,p=[])=>db.query(s,p), rows=async(s,p=[])=>(await q(s,p)).rows;
async function as(r,uid=''){await db.exec('reset role');await q("select set_config('request.jwt.claim.sub',$1,false)",[uid]);await db.exec('set role '+r)}
const invoice=(number,qty,price)=>({numero:number,client_nom:'Fictif',total_ht:qty*price,total_tva:0,total_ttc:qty*price,statut:'En attente',livraison_statut:'A ramasser',remise_pourcentage:0,remise_montant:0});
const l=(id,qty,pu)=>({article_id:id,quantite:qty,prix_unitaire:pu,remise:0,total_ht:qty*pu});
const create=async(i,ls)=>(await rows('select public.my_create_ticket_v2($1::jsonb,$2::jsonb) r',[JSON.stringify(i),JSON.stringify(ls)]))[0].r.facture.id;
const edit=async(id,p,status='En attente',ls=null)=>(await rows('select public.my_edit_ticket_v2($1,$2::jsonb,$3,$4::jsonb) r',[id,JSON.stringify(p),status,ls===null?null:JSON.stringify(ls)]))[0].r;
const close=async(id,action,note=null)=>(await rows('select public.my_close_ticket_v2($1,$2,$3) r',[id,action,note]))[0].r;
const qty=async(id)=>(await rows('select stock from public.articles where id=$1',[id]))[0].stock;
const deny=async(fn,code='22023')=>{try{await fn();assert.fail('unexpected success')}catch(e){assert.equal(e.code,code,e.message)}};
let n=0;const pass=s=>{n++;console.log('PASS',s)};
try{
 for(const f of ['fixture-schema.sql','policy-lab.sql','client-integration.sql','ticket-transaction.sql','ticket-lifecycle.sql'])await db.exec(await fs.readFile(new URL(f,import.meta.url),'utf8'));
 await q('insert into auth.users(id) values($1)',[S]);await q("insert into public.employes(id,nom,email,role,actif,auth_user_id) values($1,'Staff Test','staff@example.invalid','employe',true,$2)",[E,S]);
 await q("insert into public.articles(id,ref,nom,stock,prix_achat,cmup,prix_vente) values ($1,'TEST-1','Fictif 1',10,30,30,50),($2,'TEST-2','Fictif 2',4,40,40,50)",[P1,P2]);
 await as('authenticated',S);
 const id=await create(invoice('T-LIFE',2,50),[l(P1,2,50)]);assert.equal(await qty(P1),8);
 const e=await edit(id,{total_ht:150,total_tva:0,total_ttc:150},'En attente',[l(P1,1,50),l(P2,2,50)]);assert.equal(e.lignes.length,2);assert.equal(await qty(P1),9);assert.equal(await qty(P2),2);pass('edit replaces lines and moves only inventory difference');
 await deny(()=>edit(id,{total_ht:4950,total_ttc:4950},'En attente',[l(P1,99,50)]));assert.equal(await qty(P1),9);assert.equal(await qty(P2),2);assert.equal((await rows('select id from public.facture_lignes where facture_id=$1',[id])).length,2);pass('failed edit leaves original invoice lines and stock intact');
 const m=await edit(id,{client_tel:'0000000000',statut:'Payée'},'En attente');assert.equal(m.facture.statut,'Payée');assert.equal(await qty(P1),9);await deny(()=>edit(id,{statut:'En attente'},'En attente'));pass('payment metadata edit leaves stock unchanged; stale status rejected');
 const c=await close(id,'cancel');assert.equal(c.facture.statut,'Annulée');assert.equal(await qty(P1),10);assert.equal(await qty(P2),4);
 const c2=await close(id,'cancel');assert.equal(c2.stocks.length,0);assert.equal(await qty(P1),10);pass('cancellation and repeated cancellation restore stock once');
 const del=await close(id,'delete');assert(del.deleted);assert.equal(await qty(P1),10);assert.equal((await rows('select id from public.factures where id=$1',[id])).length,0);pass('deletion of cancelled invoice does not double-restock');
 const id2=await create(invoice('T-RET',1,50),[l(P1,1,50)]);assert.equal(await qty(P1),9);const ret=await close(id2,'carrier_return','Retour fictif');assert.equal(ret.facture.transporteur_probleme,'Retourné');assert.equal(ret.facture.probleme_note,'Retour fictif');assert.equal(await qty(P1),10);pass('carrier return records status and returns stock atomically');
 const id3=await create(invoice('T-DEL',2,50),[l(P1,2,50)]);await close(id3,'delete');assert.equal(await qty(P1),10);pass('deletion of active invoice restores stock and cascades lines');
 const id4=await create(invoice('T-DIRECT',1,50),[l(P1,1,50)]);
 await deny(()=>q("update public.factures set statut='Annulée' where id=$1",[id4]),'42501');await deny(()=>q('update public.factures set total_ht=1 where id=$1',[id4]),'42501');await deny(()=>q('delete from public.factures where id=$1',[id4]),'42501');await deny(()=>q('delete from public.facture_lignes where facture_id=$1',[id4]),'42501');assert.equal(await qty(P1),9);pass('direct cancellation, deletion and line mutation cannot bypass transactions');
 console.log(JSON.stringify({passed:n,failed:0}));
}finally{await db.close()}
