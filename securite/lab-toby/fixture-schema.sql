-- SYNTHETIC LAB ONLY. NO PRODUCTION RECORDS.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to anon,authenticated,service_role;
grant execute on function auth.uid() to anon,authenticated,service_role;
grant usage on schema public to anon,authenticated,service_role;
create table public."articles" (
  "id" uuid default gen_random_uuid() not null,
  "ref" text not null,
  "nom" text not null,
  "categorie" text,
  "prix_achat" numeric default 0,
  "prix_vente" numeric default 0,
  "stock" int4 default 0,
  "unite" text default 'pcs'::text,
  "created_at" timestamp default now(),
  "cmup" numeric default 0,
  "cout_achat" numeric default 0,
  "pv1" numeric default 0,
  "pv2" numeric default 0,
  "archived" bool default false,
  "sous_categorie" text,
  "pv3" numeric,
  "pv4" numeric
);
create table public."charges" (
  "id" uuid default gen_random_uuid() not null,
  "libelle" text not null,
  "montant" numeric default 0 not null,
  "categorie" text default 'Autre'::text,
  "date" date default CURRENT_DATE not null,
  "created_at" timestamptz default now()
);
create table public."consignataires" (
  "id" uuid default gen_random_uuid() not null,
  "nom" text not null,
  "telephone" text,
  "notes" text,
  "created_at" timestamptz default now()
);
create table public."consignation_lignes" (
  "id" uuid default gen_random_uuid() not null,
  "consignation_id" uuid,
  "article_id" uuid,
  "designation" text,
  "code_article" text,
  "qte_sortie" int4 default 0,
  "qte_vendue" int4 default 0,
  "qte_retournee" int4 default 0,
  "prix_achat" numeric default 0,
  "pv1" numeric default 0,
  "created_at" timestamptz default now()
);
create table public."consignation_paiements" (
  "id" uuid default gen_random_uuid() not null,
  "consignation_id" uuid,
  "date_paiement" date default CURRENT_DATE,
  "articles_vendus" text,
  "montant_pv1" numeric default 0,
  "montant_recu" numeric default 0,
  "remise" numeric default 0,
  "notes" text,
  "created_at" timestamptz default now()
);
create table public."consignations" (
  "id" uuid default gen_random_uuid() not null,
  "numero" text,
  "consignataire_id" uuid,
  "consignataire_nom" text,
  "date_sortie" date default CURRENT_DATE,
  "statut" text default 'ouverte'::text,
  "notes" text,
  "valeur_stock_pa" numeric default 0,
  "valeur_vente_pv1" numeric default 0,
  "total_encaisse" numeric default 0,
  "created_at" timestamptz default now()
);
create table public."employes" (
  "id" uuid default gen_random_uuid() not null,
  "nom" text not null,
  "email" text not null,
  "role" text default 'employe'::text,
  "actif" bool default true,
  "created_at" timestamp default now(),
  "mot_de_passe" text
);
create table public."facture_lignes" (
  "id" uuid default gen_random_uuid() not null,
  "facture_id" uuid,
  "article_id" uuid,
  "quantite" int4 not null,
  "prix_unitaire" numeric not null,
  "remise" numeric default 0,
  "total_ht" numeric not null
);
create table public."factures" (
  "id" uuid default gen_random_uuid() not null,
  "numero" text not null,
  "client_nom" text not null,
  "client_tel" text,
  "client_adresse" text,
  "total_ht" numeric default 0,
  "total_tva" numeric default 0,
  "total_ttc" numeric default 0,
  "statut" text default 'En attente'::text,
  "employe_id" uuid,
  "created_at" timestamp default now(),
  "livraison_statut" text default 'En préparation'::text,
  "transporteur" text default ''::text,
  "declaration" text default ''::text,
  "ville_livraison" text default ''::text,
  "exclu_calcul" bool default false,
  "remise_pourcentage" numeric default 0,
  "remise_montant" numeric default 0,
  "mode_paiement" text,
  "paiement_type" text,
  "date_paiement" date,
  "paiement_ref" text,
  "date_livraison" date,
  "transporteur_probleme" text,
  "probleme_date" date,
  "probleme_note" text,
  "port" text
);
create table public."fournisseurs" (
  "id" uuid default gen_random_uuid() not null,
  "nom" text not null,
  "tel" text,
  "email" text,
  "adresse" text,
  "created_at" timestamp default now()
);
create table public."mouvements_stock" (
  "id" uuid default gen_random_uuid() not null,
  "article_id" uuid,
  "type" text not null,
  "quantite" int4 not null,
  "motif" text,
  "employe_id" uuid,
  "created_at" timestamp default now()
);
alter table public."articles" add constraint "articles_pkey" PRIMARY KEY (id);
alter table public."articles" add constraint "articles_ref_key" UNIQUE (ref);
alter table public."charges" add constraint "charges_pkey" PRIMARY KEY (id);
alter table public."consignataires" add constraint "consignataires_pkey" PRIMARY KEY (id);
alter table public."consignation_lignes" add constraint "consignation_lignes_pkey" PRIMARY KEY (id);
alter table public."consignation_paiements" add constraint "consignation_paiements_pkey" PRIMARY KEY (id);
alter table public."consignations" add constraint "consignations_numero_key" UNIQUE (numero);
alter table public."consignations" add constraint "consignations_pkey" PRIMARY KEY (id);
alter table public."employes" add constraint "employes_email_key" UNIQUE (email);
alter table public."employes" add constraint "employes_pkey" PRIMARY KEY (id);
alter table public."facture_lignes" add constraint "facture_lignes_pkey" PRIMARY KEY (id);
alter table public."factures" add constraint "factures_numero_key" UNIQUE (numero);
alter table public."factures" add constraint "factures_pkey" PRIMARY KEY (id);
alter table public."fournisseurs" add constraint "fournisseurs_pkey" PRIMARY KEY (id);
alter table public."mouvements_stock" add constraint "mouvements_stock_pkey" PRIMARY KEY (id);
alter table public."consignation_lignes" add constraint "consignation_lignes_article_id_fkey" FOREIGN KEY (article_id) REFERENCES articles(id);
alter table public."consignation_lignes" add constraint "consignation_lignes_consignation_id_fkey" FOREIGN KEY (consignation_id) REFERENCES consignations(id) ON DELETE CASCADE;
alter table public."consignation_paiements" add constraint "consignation_paiements_consignation_id_fkey" FOREIGN KEY (consignation_id) REFERENCES consignations(id) ON DELETE CASCADE;
alter table public."consignations" add constraint "consignations_consignataire_id_fkey" FOREIGN KEY (consignataire_id) REFERENCES consignataires(id);
alter table public."facture_lignes" add constraint "facture_lignes_article_id_fkey" FOREIGN KEY (article_id) REFERENCES articles(id);
alter table public."facture_lignes" add constraint "facture_lignes_facture_id_fkey" FOREIGN KEY (facture_id) REFERENCES factures(id) ON DELETE CASCADE;
alter table public."factures" add constraint "factures_employe_id_fkey" FOREIGN KEY (employe_id) REFERENCES employes(id);
alter table public."mouvements_stock" add constraint "mouvements_stock_article_id_fkey" FOREIGN KEY (article_id) REFERENCES articles(id);
alter table public."mouvements_stock" add constraint "mouvements_stock_employe_id_fkey" FOREIGN KEY (employe_id) REFERENCES employes(id);
alter table public."articles" enable row level security;
grant select,insert,update,delete on public."articles" to anon,authenticated,service_role;
create policy lab_original_permissive on public."articles" for all to public using (true) with check (true);
alter table public."charges" enable row level security;
grant select,insert,update,delete on public."charges" to anon,authenticated,service_role;
create policy lab_original_permissive on public."charges" for all to public using (true) with check (true);
alter table public."consignataires" enable row level security;
grant select,insert,update,delete on public."consignataires" to anon,authenticated,service_role;
create policy lab_original_permissive on public."consignataires" for all to public using (true) with check (true);
alter table public."consignation_lignes" enable row level security;
grant select,insert,update,delete on public."consignation_lignes" to anon,authenticated,service_role;
create policy lab_original_permissive on public."consignation_lignes" for all to public using (true) with check (true);
alter table public."consignation_paiements" enable row level security;
grant select,insert,update,delete on public."consignation_paiements" to anon,authenticated,service_role;
create policy lab_original_permissive on public."consignation_paiements" for all to public using (true) with check (true);
alter table public."consignations" enable row level security;
grant select,insert,update,delete on public."consignations" to anon,authenticated,service_role;
create policy lab_original_permissive on public."consignations" for all to public using (true) with check (true);
alter table public."employes" enable row level security;
grant select,insert,update,delete on public."employes" to anon,authenticated,service_role;
create policy lab_original_permissive on public."employes" for all to public using (true) with check (true);
alter table public."facture_lignes" enable row level security;
grant select,insert,update,delete on public."facture_lignes" to anon,authenticated,service_role;
create policy lab_original_permissive on public."facture_lignes" for all to public using (true) with check (true);
alter table public."factures" enable row level security;
grant select,insert,update,delete on public."factures" to anon,authenticated,service_role;
create policy lab_original_permissive on public."factures" for all to public using (true) with check (true);
alter table public."fournisseurs" enable row level security;
grant select,insert,update,delete on public."fournisseurs" to anon,authenticated,service_role;
create policy lab_original_permissive on public."fournisseurs" for all to public using (true) with check (true);
alter table public."mouvements_stock" enable row level security;
grant select,insert,update,delete on public."mouvements_stock" to anon,authenticated,service_role;
create policy lab_original_permissive on public."mouvements_stock" for all to public using (true) with check (true);
