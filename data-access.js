/* Lecture paginée stable et contrôlée ; ne modifie aucune donnée. */
(function(root) {
  "use strict";
  async function readAll(makeQuery, pageSize=250) {
    const data=[], ids=new Set();
    let offset=0;
    while(true){
      const result=await makeQuery().range(offset,offset+pageSize-1);
      if(result.error) throw new Error("Lecture impossible : "+(result.error.message||"erreur serveur"));
      if(!Array.isArray(result.data)) throw new Error("Réponse de lecture invalide");
      if(!result.data.length) break;
      for(const row of result.data){
        if(row.id==null || ids.has(row.id)) throw new Error("Lecture instable ; veuillez réessayer.");
        ids.add(row.id); data.push(row);
      }
      offset+=result.data.length;
      if(result.data.length>pageSize) throw new Error("Pagination incohérente");
    }
    return {data,error:null};
  }
  root.MaisonYassineData=Object.freeze({readAll});
})(globalThis);
