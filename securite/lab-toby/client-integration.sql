-- CLIENT INTEGRATION LAB ONLY, AFTER policy-lab.sql. Do not run on production.
begin;
-- Explicitly scoped article/consignment owner mutations. No arbitrary SQL, filters,
-- table names, or fields from the browser. The role is checked against the current
-- employee mapping on every request. Owner updates are atomic with their cost fields.
create or replace function public.my_owner_mutate(p_table text,p_action text,p_payload jsonb default null,p_filter text default null,p_ids uuid[] default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare allowed text[]; k text; cols text; vals text; setters text; stmt text; result jsonb='[]'::jsonb; row_json jsonb; part jsonb;
begin
 if (select my_security.employee_role()) is distinct from 'admin' then raise exception 'Owner only' using errcode='42501'; end if;
 case p_table
   when 'articles' then allowed=array['ref','nom','categorie','prix_achat','prix_vente','stock','unite','cmup','cout_achat','pv1','pv2','archived','sous_categorie','pv3','pv4'];
   when 'consignations' then allowed=array['numero','consignataire_id','consignataire_nom','date_sortie','statut','notes','valeur_vente_pv1','total_encaisse'];
   when 'consignation_lignes' then allowed=array['consignation_id','article_id','designation','code_article','qte_sortie','qte_vendue','qte_retournee','pv1'];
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

-- An employee can enter a cost on a *new* product, but never receives it back.
-- Existing purchase costs can only be edited by the owner. Explicitly list fields.
create or replace function public.my_staff_create_article(p_row jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.articles; r public.articles; k text; cost numeric;
begin
 if (select my_security.employee_role()) not in ('admin','employe') or (select my_security.employee_role()) is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_row is null or jsonb_typeof(p_row)<>'object' then raise exception 'Invalid row' using errcode='22023'; end if;
 for k in select jsonb_object_keys(p_row) loop if k not in ('ref','nom','categorie','sous_categorie','prix_achat','prix_vente','stock','unite','pv1','pv2','pv3','pv4') then raise exception 'Field not allowed' using errcode='42501'; end if; end loop;
 a=jsonb_populate_record(null::public.articles,p_row);cost=coalesce(a.prix_achat,0);
 if a.ref is null or length(trim(a.ref))=0 or a.nom is null or length(trim(a.nom))=0 or coalesce(a.stock,0)<0 or cost<0 or cost>1000000 or cost::text in ('NaN','Infinity','-Infinity') or coalesce(a.prix_vente,0)<0 then raise exception 'Invalid article' using errcode='22023'; end if;
 insert into public.articles(ref,nom,categorie,sous_categorie,prix_achat,cmup,prix_vente,stock,unite,pv1,pv2,pv3,pv4)
 values(a.ref,a.nom,a.categorie,a.sous_categorie,cost,cost,coalesce(a.prix_vente,0),coalesce(a.stock,0),coalesce(a.unite,'pcs'),coalesce(a.pv1,0),coalesce(a.pv2,0),a.pv3,a.pv4) returning * into r;
 return to_jsonb(r)-array['prix_achat','cmup','cout_achat'];
end $$;
revoke all on function public.my_staff_create_article(jsonb) from public,anon,authenticated;
grant execute on function public.my_staff_create_article(jsonb) to authenticated;

-- Atomic outbound stock operation for manual movements; no negative stock.
create or replace function public.my_issue_stock(p_article uuid,p_qty integer,p_motif text default 'Sortie')
returns integer language plpgsql security definer set search_path='' as $$
declare actor uuid; cur integer;
begin
 actor=(select my_security.employee_id());
 if actor is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_qty is null or p_qty<=0 or p_qty>100000 then raise exception 'Invalid quantity' using errcode='22023'; end if;
 select a.stock into cur from public.articles a where a.id=p_article and coalesce(a.archived,false)=false for update;
 if not found or coalesce(cur,0)<p_qty then raise exception 'Insufficient stock' using errcode='22023'; end if;
 update public.articles set stock=cur-p_qty where id=p_article;
 insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(p_article,'sortie',p_qty,left(coalesce(p_motif,'Sortie'),300),actor);
 return cur-p_qty;
end $$;
revoke all on function public.my_issue_stock(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.my_issue_stock(uuid,integer,text) to authenticated;
commit;
