import fs from 'node:fs/promises';import vm from 'node:vm';import assert from 'node:assert/strict';
for(const name of ['app.html','siham.html']){
 const text=await fs.readFile(new URL('../../'+name,import.meta.url),'utf8');
 for(const m of text.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi))if(!/\bsrc=/.test(m[1])&&m[2].trim())new vm.Script(m[2]);
 const cat=JSON.parse(text.match(/const PRIX_CATALOGUE = (\{[^\n]*\});/)[1]);
 assert.equal(Object.keys(cat).length,204);
 for(const v of Object.values(cat))assert(!Object.hasOwn(v,'cmup')&&!Object.hasOwn(v,'prix_achat')&&!Object.hasOwn(v,'cout_achat'));
 assert(!/db\.from\('factures'\)\.(insert|delete)/.test(text));
 assert(!/db\.from\('facture_lignes'\)\.(insert|update|delete)/.test(text));
 for(const rpc of ['my_create_ticket_v2','my_edit_ticket_v2','my_close_ticket_v2','my_receive_stock','my_issue_stock'])assert(text.includes(rpc));
 console.log(name+': script syntax, 204 sales-only legacy prices, transactional ticket and stock paths OK');
}
