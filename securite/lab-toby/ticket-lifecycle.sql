-- isolated test: ticket modification, cancellation, deletion and carrier return.
begin;
create or replace function public.my_edit_ticket_v2(p_id uuid,p_patch jsonb,p_expected_status text,p_lines jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; prev public.factures; f public.factures; line record; art record; delta integer; cur integer; amount numeric; n integer; k text; accepted text[]:=array['client_nom','client_tel','ville_livraison','transporteur','declaration','remise_pourcentage','remise_montant','total_ht','total_tva','total_ttc','created_at','mode_paiement','paiement_type','date_paiement','paiement_ref','statut']; stock_rows jsonb='[]'; move_rows jsonb='[]'; result_lines jsonb; move public.mouvements_stock;
begin
 actor=(select my_security.employee_id());if actor is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into prev from public.factures where id=p_id for update;
 if not found or prev.statut is distinct from p_expected_status then raise exception 'Ticket changed or missing; reload' using errcode='22023';end if;
 if p_patch is null or jsonb_typeof(p_patch)<>'object' then raise exception 'Invalid patch' using errcode='22023';end if;
 for k in select jsonb_object_keys(p_patch) loop if not(k=any(accepted)) then raise exception 'Field not allowed' using errcode='42501';end if;end loop;
 f=jsonb_populate_record(prev,p_patch);
 if f.client_nom is null or length(trim(f.client_nom))=0 or length(f.client_nom)>300 or f.statut is null or f.statut not in ('Payée','En attente','Facilité','Annulée')
 or (prev.statut='Annulée' and (f.statut<>'Annulée' or p_lines is not null)) or (prev.statut<>'Annulée' and f.statut='Annulée')
 or f.total_ht is null or f.total_tva is null or f.total_ttc is null or least(f.total_ht,f.total_tva,f.total_ttc)<0 or greatest(f.total_ht,f.total_tva,f.total_ttc)>10000000
 or f.total_ht::text in ('NaN','Infinity','-Infinity') or f.total_tva::text in ('NaN','Infinity','-Infinity') or f.total_ttc::text in ('NaN','Infinity','-Infinity')
 or coalesce(f.remise_pourcentage,0)<0 or coalesce(f.remise_pourcentage,0)>100 or coalesce(f.remise_montant,0)<0 or abs(f.total_ht+f.total_tva-f.total_ttc)>0.02 then raise exception 'Invalid edit' using errcode='22023';end if;
 if p_lines is null and p_patch ?| array['total_ht','total_ttc','total_tva','remise_montant','remise_pourcentage'] then
   select coalesce(sum(l.total_ht),0),count(*) into amount,n from public.facture_lignes l where l.facture_id=p_id;
   if abs(amount-coalesce(f.remise_montant,0)-f.total_ht)>n*0.01+0.05 then raise exception 'Inconsistent existing ticket totals; review original lines' using errcode='22023';end if;
 end if;
 if p_lines is not null then
   if jsonb_typeof(p_lines)<>'array' then raise exception 'Invalid lines' using errcode='22023';end if;
   n=jsonb_array_length(p_lines);if n<1 or n>1000 then raise exception 'Invalid lines' using errcode='22023';end if;
   for line in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(line.value)<>'object' then raise exception 'Invalid line' using errcode='22023';end if;
    for k in select jsonb_object_keys(line.value) loop if k not in ('article_id','quantite','prix_unitaire','remise','total_ht') then raise exception 'Line field not allowed' using errcode='42501';end if;end loop;
   end loop;
   for line in select * from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer,prix_unitaire numeric,remise numeric,total_ht numeric) loop
    if line.article_id is null or line.quantite is null or line.quantite<=0 or line.quantite>100000 or line.prix_unitaire is null or line.prix_unitaire<0 or line.prix_unitaire>1000000 or line.prix_unitaire::text in ('NaN','Infinity','-Infinity') or line.total_ht is null or line.total_ht<0 or line.total_ht>10000000 or line.total_ht::text in ('NaN','Infinity','-Infinity') or abs(line.total_ht-line.prix_unitaire*line.quantite)>line.quantite*0.01+0.02 or coalesce(line.remise,0)<>0 then raise exception 'Invalid line' using errcode='22023';end if;
   end loop;
   select sum(x.total_ht) into amount from jsonb_to_recordset(p_lines) x(total_ht numeric);
   if abs(amount-coalesce(f.remise_montant,0)-f.total_ht)>n*0.01+0.05 then raise exception 'Inconsistent totals' using errcode='22023';end if;
   -- Lock the union of original and new articles in UUID order. Return only the difference.
   for art in with old as (select article_id,sum(quantite)::integer qty from public.facture_lignes where facture_id=p_id group by article_id), newer as (select x.article_id,sum(x.quantite)::integer qty from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer) group by x.article_id)
     select coalesce(old.article_id,newer.article_id) aid,coalesce(newer.qty,0)-coalesce(old.qty,0) net from old full join newer using(article_id) order by 1 loop
     select stock into cur from public.articles where id=art.aid and (art.net<=0 or coalesce(archived,false)=false) for update;
     if not found or cur is null or (art.net>0 and cur<art.net) then raise exception 'Insufficient or unknown stock' using errcode='22023';end if;
     if art.net<>0 then
      update public.articles set stock=cur-art.net where id=art.aid;
      insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(art.aid,case when art.net>0 then 'sortie' else 'entree' end,abs(art.net),'Modif ticket '||prev.numero,actor) returning * into move;
      move_rows=move_rows||jsonb_build_array(to_jsonb(move));stock_rows=stock_rows||jsonb_build_array(jsonb_build_object('id',art.aid,'stock',cur-art.net));
     end if;
   end loop;
   delete from public.facture_lignes where facture_id=p_id;
   insert into public.facture_lignes(facture_id,article_id,quantite,prix_unitaire,remise,total_ht) select p_id,x.article_id,x.quantite,x.prix_unitaire,coalesce(x.remise,0),x.total_ht from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer,prix_unitaire numeric,remise numeric,total_ht numeric);
 end if;
 update public.factures set client_nom=f.client_nom,client_tel=f.client_tel,ville_livraison=f.ville_livraison,transporteur=f.transporteur,declaration=f.declaration,remise_pourcentage=f.remise_pourcentage,remise_montant=f.remise_montant,total_ht=f.total_ht,total_tva=f.total_tva,total_ttc=f.total_ttc,created_at=f.created_at,mode_paiement=f.mode_paiement,paiement_type=f.paiement_type,date_paiement=f.date_paiement,paiement_ref=f.paiement_ref,statut=f.statut where id=p_id returning * into f;
 select coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) into result_lines from public.facture_lignes l where l.facture_id=p_id;
 return jsonb_build_object('facture',to_jsonb(f),'lignes',result_lines,'stocks',stock_rows,'mouvements',move_rows);
end $$;
create or replace function public.my_close_ticket_v2(p_id uuid,p_action text,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; f public.factures; art record; cur integer; move public.mouvements_stock; stock_rows jsonb='[]'; move_rows jsonb='[]'; result_lines jsonb; motive text;
begin
 actor=(select my_security.employee_id());if actor is null then raise exception 'Access denied' using errcode='42501';end if;
 if p_action is null or p_action not in ('cancel','delete','carrier_return') then raise exception 'Invalid action' using errcode='22023';end if;
 select * into f from public.factures where id=p_id for update;
 if not found then if p_action='delete' then return jsonb_build_object('deleted',true,'id',p_id,'stocks',stock_rows,'mouvements',move_rows);end if;raise exception 'Ticket missing' using errcode='22023';end if;
 if f.statut is distinct from 'Annulée' then
   motive=case p_action when 'delete' then 'Restitution (suppression ticket)' when 'carrier_return' then 'Retour colis' else 'Annulation ticket' end;
   for art in select article_id,sum(quantite)::integer qty from public.facture_lignes where facture_id=p_id group by article_id order by article_id loop
     select coalesce(stock,0) into cur from public.articles where id=art.article_id for update;
     if not found then raise exception 'Unknown article in historical ticket' using errcode='22023';end if;
     update public.articles set stock=cur+art.qty where id=art.article_id;
     insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(art.article_id,'entree',art.qty,motive||' '||f.numero,actor) returning * into move;
     stock_rows=stock_rows||jsonb_build_array(jsonb_build_object('id',art.article_id,'stock',cur+art.qty));move_rows=move_rows||jsonb_build_array(to_jsonb(move));
   end loop;
 end if;
 if p_action='delete' then
   delete from public.factures where id=p_id;
   return jsonb_build_object('deleted',true,'id',p_id,'stocks',stock_rows,'mouvements',move_rows);
 end if;
 if p_action='carrier_return' then
   update public.factures set statut='Annulée',transporteur_probleme='Retourné',probleme_date=current_date,probleme_note=nullif(left(trim(coalesce(p_note,'')),500),'') where id=p_id returning * into f;
 else update public.factures set statut='Annulée' where id=p_id returning * into f;end if;
 select coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) into result_lines from public.facture_lignes l where l.facture_id=p_id;
 return jsonb_build_object('facture',to_jsonb(f),'lignes',result_lines,'stocks',stock_rows,'mouvements',move_rows);
end $$;
revoke all on function public.my_edit_ticket_v2(uuid,jsonb,text,jsonb),public.my_close_ticket_v2(uuid,text,text) from public,anon,authenticated;
grant execute on function public.my_edit_ticket_v2(uuid,jsonb,text,jsonb),public.my_close_ticket_v2(uuid,text,text) to authenticated;
-- prevent bypass for ticket creation, deletion and line rewrites; payment and shipping may still update allowed fields.
revoke insert,update,delete on public.factures from authenticated;
grant update(statut,livraison_statut,declaration,client_adresse,mode_paiement,paiement_type,date_paiement,paiement_ref,exclu_calcul,date_livraison,transporteur_probleme,probleme_date,probleme_note) on public.factures to authenticated;
revoke insert,update,delete on public.facture_lignes from authenticated;
create or replace function my_security.guard_ticket_direct_update() returns trigger
language plpgsql set search_path='' as $$
begin
 if current_user='authenticated' and new.statut is distinct from old.statut and (new.statut='Annulée' or old.statut='Annulée') then raise exception 'Use atomic ticket action' using errcode='42501';end if;
 return new;
end $$;
revoke all on function my_security.guard_ticket_direct_update() from public,anon,authenticated;
create trigger my_guard_ticket_status before update of statut on public.factures for each row execute function my_security.guard_ticket_direct_update();
commit;
