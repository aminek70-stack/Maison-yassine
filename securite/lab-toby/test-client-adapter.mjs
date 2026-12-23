import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import vm from 'node:vm';
const ctx={};vm.createContext(ctx);vm.runInContext(await fs.readFile(new URL('../../secure-client.js',import.meta.url),'utf8'),ctx);
const calls=[];
function fakeQuery(name){
 const rec={name,steps:[]};calls.push(rec);let result={data:[{id:'row',stock:4,prix_achat:60,cmup:60,cout_achat:60}],error:null};
 const q={};for(const m of ['select','update','insert','delete','eq','in','order','range','limit','single','maybeSingle'])q[m]=(...args)=>{rec.steps.push([m,args]);return q};
 q.then=(resolve)=>resolve(result);return q
}
const raw={auth:{signOut(){return 'ok'}},rpc(name,args){const q=fakeQuery('rpc:'+name);calls.at(-1).args=args;return q},from(table){return fakeQuery('from:'+table)}};
let owner=true;const db=ctx.MaisonYassineSecureClient.wrap(raw,()=>owner);
let result=await db.from('articles').select('*').order('nom').range(0,249);assert.equal(calls.at(-1).name,'rpc:my_owner_articles');assert.deepEqual(calls.at(-1).steps.map(s=>s[0]),['select','order','range']);
result=await db.from('articles').update({stock:6,cmup:70}).eq('id','row');assert.equal(calls.at(-1).name,'rpc:my_owner_mutate');assert.equal(calls.at(-1).args.p_payload.cmup,70);assert.equal(calls.at(-1).args.p_filter,'id');
result=await db.from('articles').insert({ref:'F',nom:'Fake',prix_achat:11}).select().single();assert.equal(result.data.prix_achat,60);
result=await db.from('consignations').update({valeur_stock_pa:200,valeur_vente_pv1:300}).eq('id','row');assert(!('valeur_stock_pa' in calls.at(-1).args.p_payload));assert.equal(calls.at(-1).args.p_payload.valeur_vente_pv1,300);
owner=false;
result=await db.from('articles').select('*').range(0,249);assert.equal(calls.at(-1).name,'from:articles');const fields=calls.at(-1).steps[0][1][0];assert(!fields.includes('prix_achat')&&!fields.includes('cmup')&&!fields.includes('cout_achat'));
const n=calls.length;result=await db.from('articles').select('prix_achat');assert(result.error);assert.equal(calls.length,n);
result=await db.from('articles').update({cmup:70}).eq('id','row');assert(result.error);assert.equal(calls.length,n);
result=await db.from('articles').insert({ref:'X',nom:'Test',prix_achat:40}).select().single();assert.equal(calls.at(-1).name,'rpc:my_staff_create_article');assert(!('prix_achat' in result.data)&&!('cmup' in result.data));
result=await db.from('consignation_lignes').insert({article_id:'x',prix_achat:10,pv1:20}).select().single();assert.equal(calls.at(-1).name,'from:consignation_lignes');assert(!('prix_achat' in calls.at(-1).steps[0][1][0]));
result=await db.from('factures').select('*');assert.equal(calls.at(-1).name,'from:factures');assert.equal(db.auth.signOut(),'ok');
console.log('10 interactions secure-client : OK (owner, staff, restrictions, pagination, legacy calls).');
