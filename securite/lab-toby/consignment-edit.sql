-- Staging only; follow inventory-consignment.sql.
begin;
create or replace function public.my_consignation_edit_line(p_id uuid,p_line uuid,p_article uuid,p_qty int,p_pv numeric default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; c public.consignations; l public.consignation_lignes; a public.articles; diff int; aid uuid; old_qty int:=0;
begin
 actor=(select my_security.employee_id());if actor is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into c from public.consignations where id=p_id for update;
 if not found or c.statut='clôturée' then raise exception 'Consignment closed or missing' using errcode='22023';end if;
 if p_qty is null or p_qty<0 or p_qty>100000 then raise exception 'Invalid quantity' using errcode='22023';end if;
 if p_line is not null then
   select * into l from public.consignation_lignes where id=p_line and consignation_id=p_id for update;
   if not found then raise exception 'Line missing' using errcode='22023';end if;
   if p_qty<coalesce(l.qte_vendue,0)+coalesce(l.qte_retournee,0) then raise exception 'Cannot remove sold or returned units' using errcode='22023';end if;
   aid=l.article_id;old_qty=coalesce(l.qte_sortie,0);
 else
   if p_qty<1 or p_article is null or p_pv is null or p_pv<0 or p_pv>1000000 then raise exception 'Invalid article' using errcode='22023';end if;
   aid=p_article;
 end if;
 select * into a from public.articles where id=aid for update;
 if not found then raise exception 'Article missing' using errcode='22023';end if;
 diff=p_qty-old_qty;
 if diff>0 and (coalesce(a.stock,0)<diff or coalesce(a.archived,false)) then raise exception 'Insufficient stock' using errcode='22023';end if;
 if p_line is null then
   insert into public.consignation_lignes(consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1) values(p_id,aid,a.nom,a.ref,p_qty,0,0,p_pv);
 elsif p_qty=0 then
   delete from public.consignation_lignes where id=p_line;
 else
   update public.consignation_lignes set qte_sortie=p_qty where id=p_line;
 end if;
 if diff<>0 then
   update public.articles set stock=coalesce(a.stock,0)-diff where id=aid;
   insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(aid,case when diff>0 then 'sortie' else 'entree' end,abs(diff),'Modification consignation '||c.numero,actor);
 end if;
 update public.consignations set valeur_vente_pv1=(select coalesce(sum(qte_sortie*pv1),0) from public.consignation_lignes where consignation_id=p_id) where id=p_id;
 return jsonb_build_object('stocks',jsonb_build_array(jsonb_build_object('id',aid,'stock',coalesce(a.stock,0)-diff)));
end $$;
create or replace function public.my_consignation_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if (select my_security.employee_id()) is null then raise exception 'Access denied' using errcode='42501';end if;
 result=public.my_consignation_close(p_id);
 delete from public.consignation_paiements where consignation_id=p_id;
 delete from public.consignation_lignes where consignation_id=p_id;
 delete from public.consignations where id=p_id;
 return result;
end $$;
revoke all on function public.my_consignation_edit_line(uuid,uuid,uuid,int,numeric),public.my_consignation_delete(uuid) from public,anon,authenticated;
grant execute on function public.my_consignation_edit_line(uuid,uuid,uuid,int,numeric),public.my_consignation_delete(uuid) to authenticated;

-- Direct data API operations cannot bypass the transaction functions.
revoke insert(numero,consignataire_id,consignataire_nom,date_sortie,statut,notes,valeur_vente_pv1,total_encaisse),update(numero,consignataire_id,statut,notes,valeur_vente_pv1,total_encaisse),delete on public.consignations from authenticated;
revoke insert(consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1),update(consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1),delete on public.consignation_lignes from authenticated;
revoke insert,delete on public.consignation_paiements from authenticated;
create or replace function public.my_owner_mutate(p_table text,p_action text,p_payload jsonb default null,p_filter text default null,p_ids uuid[] default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare allowed text[]; k text; cols text; vals text; setters text; stmt text; result jsonb='[]'::jsonb; row_json jsonb; part jsonb;
begin
 if (select my_security.employee_role()) is distinct from 'admin' then raise exception 'Owner only' using errcode='42501'; end if;
 case p_table
   when 'articles' then allowed=array['ref','nom','categorie','prix_achat','prix_vente','stock','unite','cmup','cout_achat','pv1','pv2','archived','sous_categorie','pv3','pv4'];
   when 'consignations' then
     if p_action is distinct from 'update' then raise exception 'Use atomic consignment action' using errcode='42501';end if;
     allowed=array['consignataire_nom','date_sortie'];
   when 'consignation_lignes' then raise exception 'Use atomic consignment action' using errcode='42501';
   else raise exception 'Table not allowed' using errcode='42501';
 end case;
 if p_action not in ('insert','update','delete') or p_action is null then raise exception 'Action not allowed' using errcode='22023'; end if;
 if p_action in ('update','delete') then
   if p_filter is null or p_filter not in ('id','consignation_id') or (p_filter='consignation_id' and p_table<>'consignation_lignes') or p_ids is null or cardinality(p_ids)<1 or cardinality(p_ids)>5000 or array_position(p_ids,null) is not null then raise exception 'Missing or invalid scope' using errcode='22023'; end if;
 end if;
 if p_action='delete' then
   stmt=format('with changed as (delete from public.%I where %I=any($1) returning *) select coalesce(jsonb_agg(to_jsonb(changed)),''[]''::jsonb) from changed',p_table,p_filter);
   execute stmt into result using p_ids; return result;
 end if;
 if p_action='insert' then
   if jsonb_typeof(p_payload)='object' then p_payload=jsonb_build_array(p_payload); end if;
   if p_payload is null or jsonb_typeof(p_payload)<>'array' or jsonb_array_length(p_payload) not between 1 and 500 then raise exception 'Invalid insert' using errcode='22023'; end if;
   for row_json in select value from jsonb_array_elements(p_payload) loop
     if jsonb_typeof(row_json)<>'object' or row_json='{}'::jsonb then raise exception 'Invalid row' using errcode='22023'; end if;
     for k in select jsonb_object_keys(row_json) loop if not(k=any(allowed)) then raise exception 'Field not allowed' using errcode='42501'; end if; end loop;
     select string_agg(format('%I',x),',' order by x),string_agg(format('r.%I',x),',' order by x) into cols,vals from jsonb_object_keys(row_json) x;
     stmt=format('with changed as (insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I,$1) r returning *) select coalesce(jsonb_agg(to_jsonb(changed)),''[]''::jsonb) from changed',p_table,cols,vals,p_table);
     execute stmt into part using row_json;
     result=result||part;
   end loop;
   return result;
 end if;
 if p_payload is null or jsonb_typeof(p_payload)<>'object' or p_payload='{}'::jsonb then raise exception 'Invalid update' using errcode='22023'; end if;
 for k in select jsonb_object_keys(p_payload) loop if not(k=any(allowed)) then raise exception 'Field not allowed' using errcode='42501'; end if; end loop;
 select string_agg(format('%I=r.%I',x,x),',' order by x) into setters from jsonb_object_keys(p_payload) x;
 stmt=format('with changed as (update public.%I t set %s from jsonb_populate_record(null::public.%I,$1) r where t.%I=any($2) returning t.*) select coalesce(jsonb_agg(to_jsonb(changed)),''[]''::jsonb) from changed',p_table,setters,p_table,p_filter);
 execute stmt into result using p_payload,p_ids;
 return result;
end $$;
revoke all on function public.my_owner_mutate(text,text,jsonb,text,uuid[]) from public,anon,authenticated;
grant execute on function public.my_owner_mutate(text,text,jsonb,text,uuid[]) to authenticated;

commit;
