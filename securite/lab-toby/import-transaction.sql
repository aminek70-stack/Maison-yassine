-- TEST only; owner batch and movements are one transaction.
begin;
create or replace function public.my_owner_import(p_rows jsonb,p_mode text,p_tag text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; x record; a public.articles; r public.articles; m public.mouvements_stock; stocks jsonb:='[]'; moves jsonb:='[]'; snap_upd jsonb:='[]'; snap_created jsonb:='[]'; ns int; nc numeric; delta int; oldcost numeric; updated int:=0; created int:=0;
begin
 actor=(select my_security.employee_id());if actor is null or (select my_security.employee_role())<>'admin' then raise exception 'Access denied' using errcode='42501';end if;
 if p_mode not in ('ajouter','remplacer') or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows)<1 or jsonb_array_length(p_rows)>10000 then raise exception 'Invalid import' using errcode='22023';end if;
 if exists(select 1 from jsonb_to_recordset(p_rows) z(id uuid,ref text) group by coalesce(z.id::text,upper(z.ref)) having count(*)>1) then raise exception 'Duplicate row in import' using errcode='22023';end if;
 for x in select * from jsonb_to_recordset(p_rows) t(id uuid,expected int,ref text,nom text,categorie text,sous_categorie text,qte int,cmup numeric,pv3 numeric,pv4 numeric) order by id nulls last,ref loop
  if x.qte is null or x.qte<0 or x.qte>1000000 or coalesce(x.cmup,0)<0 or coalesce(x.cmup,0)>1000000 or coalesce(x.pv3,0)<0 or coalesce(x.pv4,0)<0 then raise exception 'Invalid import value' using errcode='22023';end if;
  if x.id is not null then
   select * into a from public.articles where id=x.id and not coalesce(archived,false) for update;
   if not found or x.expected is null or coalesce(a.stock,0)<>x.expected then raise exception 'Stock changed, refresh import' using errcode='40001';end if;
   oldcost=coalesce(nullif(a.cmup,0),a.prix_achat,0);
   ns=case when p_mode='remplacer' then x.qte else a.stock+x.qte end;
   nc=case when coalesce(x.cmup,0)<=0 then oldcost when p_mode='remplacer' then x.cmup when ns>0 then (a.stock*oldcost+x.qte*x.cmup)/ns else oldcost end;
   delta=ns-a.stock;
   update public.articles set stock=ns,cmup=nc,pv3=coalesce(x.pv3,a.pv3),pv4=coalesce(x.pv4,a.pv4) where id=a.id returning * into r;
   snap_upd=snap_upd||jsonb_build_array(jsonb_build_object('id',a.id,'d',delta,'cmup',a.cmup,'pv3',a.pv3,'pv4',a.pv4));updated=updated+1;
  else
   if nullif(trim(x.ref),'') is null or nullif(trim(x.nom),'') is null then raise exception 'Missing article fields' using errcode='22023';end if;
   insert into public.articles(ref,nom,categorie,sous_categorie,prix_achat,prix_vente,pv3,pv4,cmup,stock,unite) values(upper(x.ref),x.nom,coalesce(x.categorie,''),coalesce(x.sous_categorie,''),coalesce(x.cmup,0),coalesce(nullif(x.pv3,0),x.pv4,0),x.pv3,x.pv4,coalesce(x.cmup,0),x.qte,'pcs') returning * into r;
   delta=x.qte;snap_created=snap_created||jsonb_build_array(r.id);created=created+1;
  end if;
  if delta<>0 then
   insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(r.id,case when delta>0 then 'entree' else 'sortie' end,abs(delta),left(case when x.id is null then 'Import Excel (création)' when p_mode='remplacer' then 'Inventaire (import)' else 'Réappro (import)' end||coalesce(p_tag,''),300),actor) returning * into m;
   moves=moves||jsonb_build_array(to_jsonb(m));
  end if;
  stocks=stocks||jsonb_build_array(to_jsonb(r));
 end loop;
 return jsonb_build_object('articles',stocks,'mouvements',moves,'upd',snap_upd,'created_ids',snap_created,'updated',updated,'created',created);
end $$;
revoke all on function public.my_owner_import(jsonb,text,text) from public,anon,authenticated;
grant execute on function public.my_owner_import(jsonb,text,text) to authenticated;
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
 if r.stock>0 then
   insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(r.id,'entree',r.stock,'Création article / import Excel',(select my_security.employee_id()));
 end if;
 return to_jsonb(r)-array['prix_achat','cmup','cout_achat'];
end $$;
revoke all on function public.my_staff_create_article(jsonb) from public,anon,authenticated;
grant execute on function public.my_staff_create_article(jsonb) to authenticated;

commit;
