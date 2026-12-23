-- Isolated staging migration. Must be tested before production.
begin;
create or replace function public.my_apply_inventory(p_counts jsonb,p_complete boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; item record; a public.articles; diff integer; moves jsonb:='[]'; stocks jsonb:='[]'; m public.mouvements_stock;
begin
 actor=(select my_security.employee_id());
 if actor is null or (select my_security.employee_role())<>'admin' then raise exception 'Access denied' using errcode='42501'; end if;
 if jsonb_typeof(p_counts) is distinct from 'array' or jsonb_array_length(p_counts)<1 or jsonb_array_length(p_counts)>10000 then raise exception 'Invalid inventory' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(p_counts) as x(id uuid,expected integer,count integer) group by x.id having count(*)>1) then raise exception 'Duplicate item' using errcode='22023'; end if;
 if p_complete then
   perform id from public.articles where coalesce(archived,false)=false order by id for update;
   if exists(select 1 from public.articles a where not coalesce(a.archived,false) and coalesce(a.stock,0)>0 and not exists(select 1 from jsonb_to_recordset(p_counts) as x(id uuid,expected integer,count integer) where x.id=a.id)) then raise exception 'Inventory snapshot changed, refresh' using errcode='40001'; end if;
 end if;
 for item in select * from jsonb_to_recordset(p_counts) as x(id uuid,expected integer,count integer) order by id loop
   if item.id is null or item.expected is null or item.count is null or item.count<0 or item.count>1000000 then raise exception 'Invalid quantity' using errcode='22023';end if;
   select * into a from public.articles where id=item.id and not coalesce(archived,false) for update;
   if not found or coalesce(a.stock,0)<>item.expected then raise exception 'Stock changed, refresh' using errcode='40001';end if;
   diff=item.count-item.expected;
   if diff<>0 then
     update public.articles set stock=item.count where id=a.id;
     insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(a.id,case when diff>0 then 'entree' else 'sortie' end,abs(diff),'Inventaire (théorique '||item.expected||' → compté '||item.count||')',actor) returning * into m;
     moves=moves||jsonb_build_array(to_jsonb(m)); stocks=stocks||jsonb_build_array(jsonb_build_object('id',a.id,'stock',item.count));
   end if;
 end loop;
 return jsonb_build_object('stocks',stocks,'mouvements',moves);
end $$;
revoke all on function public.my_apply_inventory(jsonb,boolean) from public,anon,authenticated;
grant execute on function public.my_apply_inventory(jsonb,boolean) to authenticated;

-- Safe outstanding amount: original consignment value minus returned items and recorded discounts.
create or replace function public.my_consignation_balances() returns table(id uuid,net_due numeric,remaining numeric)
language sql stable security definer set search_path='' as $$
 select c.id,greatest(0,coalesce(c.valeur_vente_pv1,0)-coalesce(r.returned,0)-coalesce(p.discounts,0)),
 greatest(0,coalesce(c.valeur_vente_pv1,0)-coalesce(r.returned,0)-coalesce(p.discounts,0)-coalesce(p.received,0))
 from public.consignations c
 left join lateral (select sum(coalesce(l.qte_retournee,0)*coalesce(l.pv1,0)) returned from public.consignation_lignes l where l.consignation_id=c.id) r on true
 left join lateral (select sum(coalesce(p.remise,0)) discounts,sum(coalesce(p.montant_recu,0)) received from public.consignation_paiements p where p.consignation_id=c.id) p on true
 where (select my_security.employee_role()) in ('admin','employe');
$$;
revoke all on function public.my_consignation_balances() from public,anon,authenticated;
grant execute on function public.my_consignation_balances() to authenticated;

create or replace function public.my_consignation_create(p_numero text,p_nom text,p_tel text,p_date date,p_lines jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; line record; a public.articles; person uuid; cid uuid; stocks jsonb:='[]'; totalpv numeric:=0;
begin
 actor=(select my_security.employee_id()); if actor is null then raise exception 'Access denied' using errcode='42501';end if;
 if nullif(trim(p_numero),'') is null or nullif(trim(p_nom),'') is null or p_date is null or jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines)<1 or jsonb_array_length(p_lines)>1000 then raise exception 'Invalid consignment' using errcode='22023';end if;
 if exists(select 1 from jsonb_to_recordset(p_lines) x(article_id uuid,qte_sortie int,pv1 numeric) group by x.article_id having count(*)>1) then raise exception 'Duplicate article' using errcode='22023';end if;
 insert into public.consignataires(nom,telephone) values(trim(p_nom),p_tel) returning id into person;
 insert into public.consignations(numero,consignataire_id,consignataire_nom,date_sortie,statut,valeur_stock_pa,valeur_vente_pv1,total_encaisse) values(p_numero,person,trim(p_nom),p_date,'ouverte',0,0,0) returning id into cid;
 for line in select * from jsonb_to_recordset(p_lines) x(article_id uuid,qte_sortie int,pv1 numeric) order by article_id loop
   if line.qte_sortie is null or line.qte_sortie<1 or line.qte_sortie>100000 or line.pv1 is null or line.pv1<0 or line.pv1>1000000 then raise exception 'Invalid consignment line' using errcode='22023';end if;
   select * into a from public.articles where id=line.article_id and not coalesce(archived,false) for update;
   if not found or coalesce(a.stock,0)<line.qte_sortie then raise exception 'Insufficient stock' using errcode='22023';end if;
   insert into public.consignation_lignes(consignation_id,article_id,designation,code_article,qte_sortie,qte_vendue,qte_retournee,pv1) values(cid,a.id,a.nom,a.ref,line.qte_sortie,0,0,line.pv1);
   update public.articles set stock=a.stock-line.qte_sortie where id=a.id;
   insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(a.id,'sortie',line.qte_sortie,'Consignation '||p_numero,actor);
   stocks=stocks||jsonb_build_array(jsonb_build_object('id',a.id,'stock',a.stock-line.qte_sortie));
   totalpv=totalpv+line.qte_sortie*line.pv1;
 end loop;
 update public.consignations set valeur_vente_pv1=totalpv where id=cid;
 return jsonb_build_object('id',cid,'stocks',stocks);
end $$;
revoke all on function public.my_consignation_create(text,text,text,date,jsonb) from public,anon,authenticated;
grant execute on function public.my_consignation_create(text,text,text,date,jsonb) to authenticated;

create or replace function public.my_consignation_close(p_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; c public.consignations; l public.consignation_lignes; qty int; new_stock int; stocks jsonb:='[]';
begin
 actor=(select my_security.employee_id());if actor is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into c from public.consignations where id=p_id for update;
 if not found then raise exception 'Consignment missing' using errcode='22023';end if;
 if c.statut='clôturée' then return jsonb_build_object('stocks',stocks);end if;
 for l in select * from public.consignation_lignes where consignation_id=p_id order by article_id,id for update loop
   qty=coalesce(l.qte_sortie,0)-coalesce(l.qte_vendue,0)-coalesce(l.qte_retournee,0);
   if qty<0 then raise exception 'Invalid consignment quantities' using errcode='22023';end if;
   if qty>0 then
     update public.articles set stock=coalesce(stock,0)+qty where id=l.article_id returning stock into new_stock;
     if not found then raise exception 'Article missing' using errcode='22023';end if;
     update public.consignation_lignes set qte_retournee=coalesce(qte_retournee,0)+qty where id=l.id;
     insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(l.article_id,'entree',qty,'Retour consignation '||c.numero,actor);
     stocks=stocks||jsonb_build_array(jsonb_build_object('id',l.article_id,'stock',new_stock));
   end if;
 end loop;
 update public.consignations set statut='clôturée' where id=p_id;
 return jsonb_build_object('stocks',stocks);
end $$;
revoke all on function public.my_consignation_close(uuid) from public,anon,authenticated;
grant execute on function public.my_consignation_close(uuid) to authenticated;
create or replace function public.my_consignation_payment(p_id uuid,p_lines jsonb,p_received numeric,p_notes text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; c public.consignations; l public.consignation_lignes; item record; gross numeric:=0; total_received numeric; receipt text:=''; open_units int;
begin
 actor=(select my_security.employee_id());if actor is null then raise exception 'Access denied' using errcode='42501';end if;
 if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines)<1 or p_received is null or p_received<=0 or p_received>10000000 then raise exception 'Invalid payment' using errcode='22023';end if;
 select * into c from public.consignations where id=p_id for update;
 if not found or c.statut='clôturée' then raise exception 'Consignment closed or missing' using errcode='22023';end if;
 if exists(select 1 from jsonb_to_recordset(p_lines) x(id uuid,qty int) group by x.id having count(*)>1) then raise exception 'Duplicate line' using errcode='22023';end if;
 for item in select * from jsonb_to_recordset(p_lines) x(id uuid,qty int) order by id loop
   if item.qty is null or item.qty<=0 then raise exception 'Invalid quantity' using errcode='22023';end if;
   select * into l from public.consignation_lignes where id=item.id and consignation_id=p_id for update;
   if not found or item.qty>coalesce(l.qte_sortie,0)-coalesce(l.qte_vendue,0)-coalesce(l.qte_retournee,0) then raise exception 'Too many sold' using errcode='22023';end if;
   update public.consignation_lignes set qte_vendue=coalesce(l.qte_vendue,0)+item.qty where id=l.id;
   gross=gross+item.qty*coalesce(l.pv1,0); receipt=concat_ws(', ',nullif(receipt,''),l.designation||' × '||item.qty);
 end loop;
 if gross<=0 or p_received>gross then raise exception 'Invalid payment total' using errcode='22023';end if;
 insert into public.consignation_paiements(consignation_id,date_paiement,articles_vendus,montant_pv1,montant_recu,remise,notes) values(p_id,current_date,receipt,gross,p_received,gross-p_received,left(coalesce(p_notes,''),1000));
 select coalesce(sum(montant_recu),0) into total_received from public.consignation_paiements where consignation_id=p_id;
 select coalesce(sum(coalesce(qte_sortie,0)-coalesce(qte_vendue,0)-coalesce(qte_retournee,0)),0) into open_units from public.consignation_lignes where consignation_id=p_id;
 update public.consignations set total_encaisse=total_received,statut=case when open_units=0 then 'clôturée' else 'partiellement réglée' end where id=p_id;
 return jsonb_build_object('id',p_id,'received',total_received,'open_units',open_units);
end $$;
revoke all on function public.my_consignation_payment(uuid,jsonb,numeric,text) from public,anon,authenticated;
grant execute on function public.my_consignation_payment(uuid,jsonb,numeric,text) to authenticated;
commit;
