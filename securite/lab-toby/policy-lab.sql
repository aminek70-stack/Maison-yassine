-- Maison Yassine - laboratory draft, never run on the live Supabase project.
-- Requires an isolated copy of the 11-table schema (no customer records).
begin;
alter table public.employes add column if not exists auth_user_id uuid unique references auth.users(id) on delete set null;
create schema if not exists my_security;
revoke all on schema my_security from public,anon,authenticated;
grant usage on schema my_security to authenticated;
create or replace function my_security.employee_role() returns text
language sql stable security definer set search_path='' as $$
  select e.role from public.employes e where e.auth_user_id=(select auth.uid())
    and e.actif is true and e.role in ('admin','employe') and (select auth.uid()) is not null
$$;
create or replace function my_security.employee_id() returns uuid
language sql stable security definer set search_path='' as $$
  select e.id from public.employes e where e.auth_user_id=(select auth.uid())
    and e.actif is true and e.role in ('admin','employe') and (select auth.uid()) is not null
$$;
revoke all on function my_security.employee_role(),my_security.employee_id() from public,anon,authenticated;
grant execute on function my_security.employee_role(),my_security.employee_id() to authenticated;

create or replace function public.my_employee_profile()
returns table(id uuid,nom text,email text,role text,actif boolean)
language sql stable security definer set search_path='' as $$
  select e.id,e.nom,e.email,e.role,e.actif from public.employes e
  where e.auth_user_id=(select auth.uid()) and e.actif is true
    and e.role in ('admin','employe') and (select auth.uid()) is not null
$$;
revoke all on function public.my_employee_profile() from public,anon,authenticated;
grant execute on function public.my_employee_profile() to authenticated;

-- Remove ALL previous permissive policies and table/column grants.
do $$
declare t text; p record; col record;
begin
  foreach t in array array['articles','charges','consignataires','consignation_lignes','consignation_paiements','consignations','employes','facture_lignes','factures','fournisseurs','mouvements_stock'] loop
    execute format('alter table public.%I enable row level security',t);
    for p in select policyname from pg_policies where schemaname='public' and tablename=t loop
      execute format('drop policy %I on public.%I',p.policyname,t);
    end loop;
    execute format('revoke all on public.%I from public,anon,authenticated',t);
    for col in select column_name from information_schema.columns where table_schema='public' and table_name=t loop
      execute format('revoke all privileges (%I) on public.%I from public,anon,authenticated',col.column_name,t);
    end loop;
  end loop;
end $$;

-- All operational tables: only an active linked employee or owner, never anonymous.
-- Direct operations here preserve historical scope for isolated first-phase testing.
-- Replace multi-write business flows with atomic RPCs before any production cutover.
do $$
declare t text;
begin
  foreach t in array array['articles','consignataires','consignation_lignes','consignation_paiements','consignations','facture_lignes','factures','fournisseurs'] loop
    execute format('create policy active_read on public.%I for select to authenticated using ((select my_security.employee_role()) in (''admin'',''employe''))',t);
    execute format('create policy active_insert on public.%I for insert to authenticated with check ((select my_security.employee_role()) in (''admin'',''employe''))',t);
    execute format('create policy active_update on public.%I for update to authenticated using ((select my_security.employee_role()) in (''admin'',''employe'')) with check ((select my_security.employee_role()) in (''admin'',''employe''))',t);
    execute format('create policy active_delete on public.%I for delete to authenticated using ((select my_security.employee_role()) in (''admin'',''employe''))',t);
  end loop;
end $$;
grant select,insert on public.consignataires to authenticated;
grant select,insert,update,delete on public.factures,public.facture_lignes,public.fournisseurs to authenticated;
grant select,insert,delete on public.consignation_paiements to authenticated;

-- Same authenticated database role for both user types, so column grants keep all
-- purchase values off the direct API. Owner-specific functions below expose them
-- only after checking the live employee record.
grant select(id,ref,nom,categorie,prix_vente,stock,unite,created_at,pv1,pv2,archived,sous_categorie,pv3,pv4),
      insert(ref,nom,categorie,prix_vente,stock,unite,pv1,pv2,archived,sous_categorie,pv3,pv4),
      update(ref,nom,categorie,prix_vente,stock,unite,pv1,pv2,archived,sous_categorie,pv3,pv4),
      delete on public.articles to authenticated;
grant select(id,numero,consignataire_id,consignataire_nom,date_sortie,statut,notes,valeur_vente_pv1,total_encaisse,created_at),
      insert(numero,consignataire_id,consignataire_nom,date_sortie,statut,notes,valeur_vente_pv1,total_encaisse),
      update(numero,consignataire_id,consignataire_nom,date_sortie,statut,notes,valeur_vente_pv1,total_encaisse),
      delete on public.consignations to authenticated;
grant select(id,consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1,created_at),
      insert(consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1),
      update(consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1),
      delete on public.consignation_lignes to authenticated;

-- Financial charges are available to the owner only.
grant select,insert,update,delete on public.charges to authenticated;
create policy owner_charges on public.charges for all to authenticated
using ((select my_security.employee_role())='admin') with check ((select my_security.employee_role())='admin');

-- Employees: owner can list safe fields; employee can only read their own row.
grant select(id,nom,email,role,actif) on public.employes to authenticated;
create policy employee_safe_read on public.employes for select to authenticated
using ((select my_security.employee_role())='admin' or
       ((select my_security.employee_role())='employe' and auth_user_id=(select auth.uid())));
-- No direct writes, role changes or password reads. Server-only employee management.

grant select,insert,delete on public.mouvements_stock to authenticated;
create policy stock_movement_read on public.mouvements_stock for select to authenticated
using ((select my_security.employee_role()) in ('admin','employe'));
create policy stock_movement_insert on public.mouvements_stock for insert to authenticated
with check ((select my_security.employee_role())='admin' or
            ((select my_security.employee_role())='employe' and employe_id=(select my_security.employee_id())));
create policy stock_movement_delete on public.mouvements_stock for delete to authenticated
using ((select my_security.employee_role())='admin');

-- Owner-only cost view through checked RPCs; no direct unrestricted SELECT *.
create or replace function public.my_owner_articles() returns setof public.articles
language sql stable security definer set search_path='' as $$
  select a.* from public.articles a where (select my_security.employee_role())='admin'
$$;
create or replace function public.my_owner_consignations() returns setof public.consignations
language sql stable security definer set search_path='' as $$
  select c.* from public.consignations c where (select my_security.employee_role())='admin'
$$;
create or replace function public.my_owner_consignation_lignes() returns setof public.consignation_lignes
language sql stable security definer set search_path='' as $$
  select l.* from public.consignation_lignes l where (select my_security.employee_role())='admin'
$$;
create or replace function public.my_owner_set_article_cost(p_id uuid,p_pa numeric,p_cmup numeric,p_cout numeric)
returns boolean language plpgsql security definer set search_path='' as $$
begin
  if (select my_security.employee_role()) is distinct from 'admin' then raise exception 'Owner only' using errcode='42501'; end if;
  if p_pa is null or p_cmup is null or p_cout is null or least(p_pa,p_cmup,p_cout)<0 or greatest(p_pa,p_cmup,p_cout)>1000000 or p_pa::text in ('NaN','Infinity','-Infinity') or p_cmup::text in ('NaN','Infinity','-Infinity') or p_cout::text in ('NaN','Infinity','-Infinity') then raise exception 'Invalid cost' using errcode='22023'; end if;
  update public.articles set prix_achat=p_pa,cmup=p_cmup,cout_achat=p_cout where id=p_id;
  return found;
end $$;
revoke all on function public.my_owner_articles(),public.my_owner_consignations(),public.my_owner_consignation_lignes(),public.my_owner_set_article_cost(uuid,numeric,numeric,numeric) from public,anon,authenticated;
grant execute on function public.my_owner_articles(),public.my_owner_consignations(),public.my_owner_consignation_lignes(),public.my_owner_set_article_cost(uuid,numeric,numeric,numeric) to authenticated;

-- Consignment cost snapshot and totals calculated on server, not sent by Siham.
create or replace function my_security.set_consignation_cost() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' or new.article_id is distinct from old.article_id then
    select coalesce(nullif(a.cmup,0),a.prix_achat,0) into new.prix_achat from public.articles a where a.id=new.article_id;
    new.prix_achat=coalesce(new.prix_achat,0);
  end if;
  return new;
end $$;
create or replace function my_security.recalc_consignation_cost() returns trigger
language plpgsql security definer set search_path='' as $$
declare c uuid;
begin
  for c in select distinct x from unnest(case when tg_op='INSERT' then array[new.consignation_id] when tg_op='DELETE' then array[old.consignation_id] else array[old.consignation_id,new.consignation_id] end) u(x) where x is not null loop
    update public.consignations set valeur_stock_pa=(select coalesce(sum(coalesce(l.qte_sortie,0)*coalesce(l.prix_achat,0)),0) from public.consignation_lignes l where l.consignation_id=c) where id=c;
  end loop;
  return null;
end $$;
revoke all on function my_security.set_consignation_cost(),my_security.recalc_consignation_cost() from public,anon,authenticated;
create trigger my_cost_snapshot before insert or update of article_id on public.consignation_lignes for each row execute function my_security.set_consignation_cost();
create trigger my_cost_total after insert or update or delete on public.consignation_lignes for each row execute function my_security.recalc_consignation_cost();

-- Atomic receiving lab API. Does not disclose costs.
-- A supplied purchase price is used only to compute weighted average cost server-side.
create or replace function public.my_receive_stock(p_article uuid,p_qty integer,p_unit_cost numeric default null,p_motif text default 'Arrivage')
returns integer language plpgsql security definer set search_path='' as $$
declare actor uuid; previous_stock integer; old_cmup numeric; next_cmup numeric;
begin
  actor=(select my_security.employee_id());
  if actor is null then raise exception 'Access denied' using errcode='42501'; end if;
  if p_qty is null or p_qty<=0 or p_qty>100000 or (p_unit_cost is not null and (p_unit_cost<0 or p_unit_cost>1000000 or p_unit_cost::text in ('NaN','Infinity','-Infinity'))) then raise exception 'Invalid receipt' using errcode='22023'; end if;
  select coalesce(a.stock,0),coalesce(nullif(a.cmup,0),a.prix_achat,0) into previous_stock,old_cmup from public.articles a where a.id=p_article and coalesce(a.archived,false)=false for update;
  if not found or previous_stock<0 then raise exception 'Unknown article or invalid stock' using errcode='22023'; end if;
  next_cmup=case when p_unit_cost is null then old_cmup else ((previous_stock*old_cmup)+(p_qty*p_unit_cost))/(previous_stock+p_qty) end;
  update public.articles set stock=previous_stock+p_qty,cmup=next_cmup where id=p_article;
  insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values (p_article,'entree',p_qty,left(coalesce(p_motif,'Arrivage'),300),actor);
  return previous_stock+p_qty;
end $$;
revoke all on function public.my_receive_stock(uuid,integer,numeric,text) from public,anon,authenticated;
grant execute on function public.my_receive_stock(uuid,integer,numeric,text) to authenticated;

-- Restricted atomic ticket prototype: one invoice, its lines, inventory and movements.
-- Full legacy semantics (packs, transport, discounts, returns and settlement) must be
-- migrated to transactional APIs before production. This test version is not a replacement.
create or replace function public.my_create_ticket_lab(p_numero text,p_client text,p_lines jsonb,p_delivery text default 'En préparation')
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid; invoice uuid; l record; cur_stock integer; amount numeric=0; line_count integer; unit_price numeric; 
begin
  actor=(select my_security.employee_id());
  if actor is null then raise exception 'Access denied' using errcode='42501'; end if;
  if p_numero is null or length(trim(p_numero))=0 or length(p_numero)>80 or p_client is null or length(trim(p_client))=0 or length(p_client)>200
    or p_lines is null or jsonb_typeof(p_lines)<>'array' or p_delivery is null or p_delivery not in ('En préparation','A ramasser') then raise exception 'Invalid ticket' using errcode='22023'; end if;
  line_count=jsonb_array_length(p_lines);
  if line_count<1 or line_count>100 then raise exception 'Invalid lines' using errcode='22023'; end if;
  -- Row locks in deterministic UUID order; duplicates consolidated only if the price matches.
  for l in select x.article_id,sum(x.quantite)::integer qty,min(x.prix_unitaire) price,max(x.prix_unitaire) max_price,count(*) n,count(x.quantite) nn,count(x.prix_unitaire) pn,min(x.quantite) min_qty
           from jsonb_to_recordset(p_lines) as x(article_id uuid,quantite integer,prix_unitaire numeric) group by x.article_id order by x.article_id loop
    if l.article_id is null or l.n<>l.nn or l.n<>l.pn or l.min_qty<=0 or l.qty>100000 or l.price<0 or l.price>1000000 or l.price::text in ('NaN','Infinity','-Infinity') or l.max_price<>l.price then raise exception 'Invalid line' using errcode='22023'; end if;
    select coalesce(a.stock,0) into cur_stock from public.articles a where a.id=l.article_id and coalesce(a.archived,false)=false for update;
    if not found or cur_stock<l.qty then raise exception 'Insufficient stock' using errcode='22023'; end if;
    amount=amount+l.qty*l.price;
  end loop;
  insert into public.factures(numero,client_nom,total_ht,total_tva,total_ttc,statut,employe_id,livraison_statut)
     values (p_numero,p_client,amount,0,amount,'En attente',actor,p_delivery) returning id into invoice;
  for l in select x.article_id,sum(x.quantite)::integer qty,min(x.prix_unitaire) price from jsonb_to_recordset(p_lines) as x(article_id uuid,quantite integer,prix_unitaire numeric) group by x.article_id order by x.article_id loop
    insert into public.facture_lignes(facture_id,article_id,quantite,prix_unitaire,remise,total_ht) values(invoice,l.article_id,l.qty,l.price,0,l.qty*l.price);
    update public.articles set stock=stock-l.qty where id=l.article_id;
    insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(l.article_id,'sortie',l.qty,'Ticket '||p_numero,actor);
  end loop;
  return invoice;
end $$;
revoke all on function public.my_create_ticket_lab(text,text,jsonb,text) from public,anon,authenticated;
grant execute on function public.my_create_ticket_lab(text,text,jsonb,text) to authenticated;
commit;
-- STOP: lab only. Do not apply production or merge until the clients are adapted,
-- complete privileges and every original workflow are verified, and a rollback is approved.
