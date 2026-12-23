-- Isolated test only. Full legacy create-ticket payload; do not deploy yet.
begin;
create or replace function public.my_create_ticket_v2(p_invoice jsonb,p_lines jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; f public.factures; line record; art record; result_rows jsonb='[]'; stock_rows jsonb='[]'; movement_rows jsonb='[]'; inserted public.facture_lignes; move public.mouvements_stock; sum_lines numeric; n integer; k text; header_allowed text[]:=array['numero','client_nom','client_tel','client_adresse','ville_livraison','transporteur','declaration','remise_pourcentage','remise_montant','total_ht','total_tva','total_ttc','statut','livraison_statut','mode_paiement','paiement_type','date_paiement','paiement_ref','created_at','port'];
begin
 actor=(select my_security.employee_id());
 if actor is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_invoice is null or jsonb_typeof(p_invoice)<>'object' or p_lines is null or jsonb_typeof(p_lines)<>'array' then raise exception 'Invalid ticket' using errcode='22023';end if;
 n=jsonb_array_length(p_lines);if n<1 or n>1000 then raise exception 'Invalid lines' using errcode='22023';end if;
 for k in select jsonb_object_keys(p_invoice) loop if not(k=any(header_allowed)) then raise exception 'Field not allowed' using errcode='42501';end if;end loop;
 f=jsonb_populate_record(null::public.factures,p_invoice);
 if f.numero is null or length(trim(f.numero))=0 or length(f.numero)>80 or f.client_nom is null or length(trim(f.client_nom))=0 or length(f.client_nom)>300
 or f.statut is null or f.statut not in ('Payée','En attente') or f.livraison_statut is null or f.livraison_statut not in ('A ramasser','En préparation')
 or f.total_ht is null or f.total_tva is null or f.total_ttc is null or f.total_ht<0 or f.total_tva<0 or f.total_ttc<0 or greatest(f.total_ht,f.total_tva,f.total_ttc)>10000000 or f.total_ht::text in ('NaN','Infinity','-Infinity') or f.total_tva::text in ('NaN','Infinity','-Infinity') or f.total_ttc::text in ('NaN','Infinity','-Infinity')
 or coalesce(f.remise_pourcentage,0)<0 or coalesce(f.remise_pourcentage,0)>100 or coalesce(f.remise_montant,0)<0 then raise exception 'Invalid ticket fields' using errcode='22023';end if;
 for line in select value from jsonb_array_elements(p_lines) loop
   if jsonb_typeof(line.value)<>'object' then raise exception 'Invalid line' using errcode='22023';end if;
   for k in select jsonb_object_keys(line.value) loop if k not in ('article_id','quantite','prix_unitaire','remise','total_ht') then raise exception 'Line field not allowed' using errcode='42501';end if;end loop;
 end loop;
 for line in select * from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer,prix_unitaire numeric,remise numeric,total_ht numeric) loop
  if line.article_id is null or line.quantite is null or line.quantite<=0 or line.quantite>100000 or line.prix_unitaire is null or line.prix_unitaire<0 or line.prix_unitaire>1000000 or line.prix_unitaire::text in ('NaN','Infinity','-Infinity') or line.total_ht is null or line.total_ht<0 or line.total_ht::text in ('NaN','Infinity','-Infinity') or line.total_ht>10000000 or abs(line.total_ht-line.prix_unitaire*line.quantite)>line.quantite*0.01+0.02 or coalesce(line.remise,0)<>0 then raise exception 'Invalid ticket line' using errcode='22023';end if;
 end loop;
 select sum(x.total_ht) into sum_lines from jsonb_to_recordset(p_lines) x(total_ht numeric);
 -- Expanded pack totals are rounded per component in the legacy client.
 if abs(sum_lines-coalesce(f.remise_montant,0)-f.total_ht)>n*0.01+0.05 or abs(f.total_ht+f.total_tva-f.total_ttc)>0.02 then raise exception 'Inconsistent ticket totals' using errcode='22023';end if;
 -- Deterministic row locks and aggregate stock check. Every write rolls back together.
 for art in select x.article_id,sum(x.quantite)::integer qty from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer) group by x.article_id order by x.article_id loop
  perform 1 from public.articles a where a.id=art.article_id and coalesce(a.archived,false)=false and a.stock>=art.qty for update;
  if not found then raise exception 'Insufficient or archived stock' using errcode='22023';end if;
 end loop;
 insert into public.factures(numero,client_nom,client_tel,client_adresse,ville_livraison,transporteur,declaration,remise_pourcentage,remise_montant,total_ht,total_tva,total_ttc,statut,livraison_statut,mode_paiement,paiement_type,date_paiement,paiement_ref,created_at,port,employe_id)
 values(f.numero,f.client_nom,f.client_tel,f.client_adresse,f.ville_livraison,f.transporteur,f.declaration,coalesce(f.remise_pourcentage,0),coalesce(f.remise_montant,0),f.total_ht,f.total_tva,f.total_ttc,f.statut,f.livraison_statut,f.mode_paiement,f.paiement_type,f.date_paiement,f.paiement_ref,coalesce(f.created_at,now()),f.port,actor)
 returning * into f;
 for line in select * from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer,prix_unitaire numeric,remise numeric,total_ht numeric) loop
   insert into public.facture_lignes(facture_id,article_id,quantite,prix_unitaire,remise,total_ht) values(f.id,line.article_id,line.quantite,line.prix_unitaire,coalesce(line.remise,0),line.total_ht) returning * into inserted;
   result_rows=result_rows||jsonb_build_array(to_jsonb(inserted));
 end loop;
 for art in select x.article_id,sum(x.quantite)::integer qty from jsonb_to_recordset(p_lines) x(article_id uuid,quantite integer) group by x.article_id order by x.article_id loop
   update public.articles set stock=stock-art.qty where id=art.article_id;
   insert into public.mouvements_stock(article_id,type,quantite,motif,employe_id) values(art.article_id,'sortie',art.qty,'Ticket '||f.numero,actor) returning * into move;
   movement_rows=movement_rows||jsonb_build_array(to_jsonb(move));
   stock_rows=stock_rows||jsonb_build_array((select jsonb_build_object('id',a.id,'stock',a.stock) from public.articles a where a.id=art.article_id));
 end loop;
 return jsonb_build_object('facture',to_jsonb(f),'lignes',result_rows,'stocks',stock_rows,'mouvements',movement_rows);
end $$;
revoke all on function public.my_create_ticket_v2(jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.my_create_ticket_v2(jsonb,jsonb) to authenticated;
commit;
