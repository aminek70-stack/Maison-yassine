import { PGlite } from '@electric-sql/pglite';
import fs from 'node:fs/promises';
import assert from 'node:assert/strict';
const db=new PGlite();await db.waitReady;
const uuid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const A=uuid(1),S=uuid(2),EA=uuid(11),ES=uuid(12);
const query=(s,p=[])=>db.query(s,p),rows=async(s,p=[])=>(await query(s,p)).rows;
async function as(role,uid=''){await db.exec('reset role');await query("select set_config('request.jwt.claim.sub',$1,false)",[uid]);await db.exec('set role '+role)}
let passed=0;
async function test(label,fn){await fn();passed++;console.log('PASS',label);await db.exec('reset role')}
async function denied(fn,code='42501'){try{await fn();assert.fail('Expected denial')}catch(e){assert.equal(e.code,code,e.message)}}
const mutate=async(table,action,row=null,filter=null,ids=null)=>(await rows('select public.my_owner_mutate($1,$2,$3::jsonb,$4,$5::uuid[]) result',[table,action,row===null?null:JSON.stringify(row),filter,ids]))[0].result;
let aid,sid;
try{
 for(const f of ['fixture-schema.sql','policy-lab.sql','client-integration.sql'])await db.exec(await fs.readFile(new URL(f,import.meta.url),'utf8'));
 await query('insert into auth.users(id) values ($1),($2)',[A,S]);await query("insert into public.employes(id,nom,email,role,actif,auth_user_id) values($1,'Owner Test','owner@example.invalid','admin',true,$2),($3,'Staff Test','staff@example.invalid','employe',true,$4)",[EA,A,ES,S]);
 await test('owner article creation returns complete record and defaults',async()=>{await as('authenticated',A);const r=await mutate('articles','insert',{ref:'SYN-1',nom:'Article test',stock:12,prix_achat:60,prix_vente:100,cmup:60});assert.equal(r.length,1);aid=r[0].id;assert.equal(Number(r[0].prix_achat),60);assert.equal(r[0].unite,'pcs');assert.equal(r[0].stock,12)});
 await test('owner update is scoped and retains unchanged fields',async()=>{await as('authenticated',A);const r=await mutate('articles','update',{prix_achat:66,stock:13},'id',[aid]);assert.equal(r.length,1);assert.equal(Number(r[0].prix_achat),66);assert.equal(r[0].ref,'SYN-1');assert.equal(r[0].stock,13)});
 await test('owner bulk archive preserves scope',async()=>{await as('authenticated',A);const r=await mutate('articles','insert',{ref:'SYN-ARCH',nom:'Archive test',stock:1});const a=await mutate('articles','update',{archived:true,stock:0},'id',[r[0].id]);assert.equal(a[0].archived,true);assert.equal(a[0].stock,0);assert.equal((await rows('select stock from public.my_owner_articles() where id=$1',[aid]))[0].stock,13)});
 await test('staff cannot invoke owner mutation or private fields',async()=>{await as('authenticated',S);await denied(()=>mutate('articles','update',{prix_achat:1},'id',[aid]));await denied(()=>query('select prix_achat from public.articles'));await denied(()=>query("update public.articles set cmup=1 where id=$1",[aid]))});
 await test('staff can create new item with entered cost but response contains no costs',async()=>{await as('authenticated',S);const r=(await rows('select public.my_staff_create_article($1::jsonb) result',[JSON.stringify({ref:'SYN-2',nom:'Article staff',stock:4,prix_achat:40,prix_vente:70})]))[0].result;sid=r.id;assert(!('prix_achat' in r)&&!('cmup' in r)&&!('cout_achat' in r));assert.equal(r.stock,4);await as('authenticated',A);assert.equal(Number((await rows('select prix_achat from public.my_owner_articles() where id=$1',[sid]))[0].prix_achat),40)});
 await test('staff ordinary article update does not alter purchase cost',async()=>{await as('authenticated',S);await query('update public.articles set nom=$1,prix_vente=$2 where id=$3',['Edited test',75,sid]);await as('authenticated',A);const r=(await rows('select * from public.my_owner_articles() where id=$1',[sid]))[0];assert.equal(r.nom,'Edited test');assert.equal(Number(r.prix_achat),40)});
 await test('owner mutation cannot select arbitrary table, fields or unrestricted update',async()=>{await as('authenticated',A);await denied(()=>mutate('employes','update',{role:'admin'},'id',[ES]));await denied(()=>mutate('articles','update',{mot_de_passe:'bad'},'id',[aid]));await denied(()=>mutate('articles','update',{stock:0}), '22023')});
 await test('staff stock issue is atomic and blocks insufficient stock',async()=>{await as('authenticated',S);assert.equal((await rows("select public.my_issue_stock($1,2,'Test issue') n",[sid]))[0].n,2);await denied(()=>query("select public.my_issue_stock($1,99,'Bad issue')",[sid]),'22023');assert.equal((await rows('select stock from public.articles where id=$1',[sid]))[0].stock,2);assert.equal((await rows("select quantite from public.mouvements_stock where motif='Test issue'"))[0].quantite,2)});
 await test('anonymous cannot use client integration RPCs',async()=>{await as('anon');await denied(()=>mutate('articles','insert',{nom:'bad'}));await denied(()=>query('select public.my_staff_create_article($1::jsonb)',['{}']));await denied(()=>query('select public.my_issue_stock($1,1)',[sid]))});
 console.log(JSON.stringify({passed,failed:0}));
}finally{await db.close()}
