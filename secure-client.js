/* Maison Yassine — client adapter for the isolated security lab.
   Production must NOT use this until the corresponding RPCs, Auth and routes are tested. */
(function(root){
  'use strict';
  const safe={
    articles:'id,ref,nom,categorie,prix_vente,stock,unite,created_at,pv1,pv2,archived,sous_categorie,pv3,pv4',
    consignations:'id,numero,consignataire_id,consignataire_nom,date_sortie,statut,notes,valeur_vente_pv1,total_encaisse,created_at',
    consignation_lignes:'id,consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1,created_at'
  };
  const ownerRPC={articles:'my_owner_articles',consignations:'my_owner_consignations',consignation_lignes:'my_owner_consignation_lignes'};
  const derived={consignations:['valeur_stock_pa'],consignation_lignes:['prix_achat']};
  const costs=['prix_achat','cmup','cout_achat'];
  function error(message){return {data:null,error:{message}}}
  function omit(payload,keys){if(Array.isArray(payload))return payload.map(p=>omit(p,keys));return Object.fromEntries(Object.entries(payload||{}).filter(([k])=>!keys.includes(k)))}
  function contains(payload,keys){return (Array.isArray(payload)?payload:[payload]).some(p=>keys.some(k=>Object.prototype.hasOwnProperty.call(p||{},k)))}
  class SecureQuery{
    constructor(raw,table,isOwner){this.raw=raw;this.table=table;this.isOwner=isOwner;this.op='read';this.payload=null;this.filters=[];this.modifiers=[];this.selection=null;this.returnMode=null;this.promise=null}
    select(cols='*'){this.selection=cols;return this}
    insert(data){this.op='insert';this.payload=data;return this}
    update(data){this.op='update';this.payload=data;return this}
    delete(){this.op='delete';return this}
    eq(col,val){this.filters.push(['eq',col,val]);return this}
    in(col,vals){this.filters.push(['in',col,vals]);return this}
    order(...args){this.modifiers.push(['order',args]);return this}
    range(...args){this.modifiers.push(['range',args]);return this}
    limit(...args){this.modifiers.push(['limit',args]);return this}
    single(){this.returnMode='single';return this}
    maybeSingle(){this.returnMode='maybeSingle';return this}
    queryFilters(q){for(const [m,c,v] of this.filters)q=q[m](c,v);for(const [m,args] of this.modifiers)q=q[m](...args);if(this.returnMode)q=q[this.returnMode]();return q}
    safeSelection(){if(this.isOwner||!this.selection||this.selection==='*')return this.isOwner?(this.selection||'*'):safe[this.table];const allowed=new Set(safe[this.table].split(','));const requested=this.selection.split(',').map(x=>x.trim());return requested.every(k=>allowed.has(k))?requested.join(','):null}
    normalizeRPC(result,forceReturn=false){
      if(result.error)return result;
      if(!this.selection&&!forceReturn)return {...result,data:null};
      let rows=Array.isArray(result.data)?result.data:result.data==null?[]:[result.data];
      if(!this.isOwner){const fields=safe[this.table].split(',');rows=rows.map(r=>Object.fromEntries(fields.filter(f=>Object.prototype.hasOwnProperty.call(r,f)).map(f=>[f,r[f]])))}
      if(this.returnMode==='single'&&rows.length!==1)return error('Une ligne attendue, '+rows.length+' reçue(s).');
      if(this.returnMode==='maybeSingle'&&rows.length>1)return error('Plusieurs lignes reçues.');
      return {...result,data:this.returnMode?(rows[0]||null):rows}
    }
    sanitize(result){if(this.isOwner||!result||result.error||result.data==null)return result;const fields=safe[this.table].split(',');const clean=r=>Object.fromEntries(fields.filter(f=>Object.prototype.hasOwnProperty.call(r,f)).map(f=>[f,r[f]]));return {...result,data:Array.isArray(result.data)?result.data.map(clean):clean(result.data)}}
    async execute(){
      const table=this.table,owner=this.isOwner, cols=this.safeSelection();
      if(this.op==='read'){
        if(!cols)return error('Colonnes réservées au propriétaire.');
        const q=owner?this.raw.rpc(ownerRPC[table]).select(cols):this.raw.from(table).select(cols);
        return this.sanitize(await this.queryFilters(q));
      }
      const payload=derived[table]?omit(this.payload,derived[table]):this.payload;
      if(owner){
        if(this.op!=='insert'&&(this.filters.length!==1||this.modifiers.length))return error('Écriture sans périmètre autorisé.');
        const [m,col,v]=this.filters[0]||[];
        const ids=m==='eq'?[v]:m==='in'?v:null;
        let result=await this.raw.rpc('my_owner_mutate',{p_table:table,p_action:this.op,p_payload:this.op==='delete'?null:payload,p_filter:col||null,p_ids:ids});
        if(!result.error&&this.op==='update'&&(!Array.isArray(result.data)||result.data.length===0))return error('Article ou enregistrement introuvable.');
        return this.normalizeRPC(result)
      }
      if(table==='articles'&&this.op==='insert'){
        if(Array.isArray(payload))return error('Import par article requis dans cette version de test.');
        const result=await this.raw.rpc('my_staff_create_article',{p_row:payload});
        return this.normalizeRPC(result)
      }
      if(table==='articles'&&this.op==='update'&&contains(payload,costs))return error('Coûts réservés à Amine ; utiliser le mouvement de stock sécurisé.');
      let q=this.op==='delete'?this.raw.from(table).delete():this.raw.from(table)[this.op](payload);
      if(this.selection){if(!cols)return error('Colonnes réservées au propriétaire.');q=q.select(cols)}
      return this.sanitize(await this.queryFilters(q))
    }
    then(resolve,reject){if(!this.promise)this.promise=this.execute();return this.promise.then(resolve,reject)}
    catch(reject){return this.then(undefined,reject)}
  }
  function wrap(raw,isOwner){
    return new Proxy(raw,{get(target,prop){
      if(prop==='from')return table=>Object.prototype.hasOwnProperty.call(safe,table)?new SecureQuery(raw,table,isOwner()===true):target.from(table);
      const value=Reflect.get(target,prop,target);return typeof value==='function'?value.bind(target):value
    }})
  }
  root.MaisonYassineSecureClient=Object.freeze({wrap})
})(globalThis);
