-- BROUILLON : CONTRÔLES DE RÔLES (ENVIRONNEMENT DE TEST ISOLÉ UNIQUEMENT).
-- Ne pas appliquer en production avant migration complète des accès métier,
-- gestion des employés via Auth et tests de non-régression.
-- Prérequis : brouillon_profil_auth.sql et comptes Auth associés à employes.
begin;
create schema if not exists my_security;
revoke all on schema my_security from public, anon, authenticated;
grant usage on schema my_security to authenticated;
create or replace function my_security.current_employee_role()
returns text language sql stable security definer set search_path = ''
as $$
  select e.role from public.employes e
  where e.auth_user_id = (select auth.uid()) and e.actif is true
    and e.role in ('admin','employe')
    and (select auth.uid()) is not null
$$;
revoke all on function my_security.current_employee_role() from public, anon, authenticated;
grant execute on function my_security.current_employee_role() to authenticated;

-- Premières tables sensibles : suppression TOTALE des politiques historiques.
-- Les contrôles pour les neuf autres tables restent à implémenter, notamment
-- séparation des coûts/marges des données opérationnelles (pas de SELECT * Siham).
do $$
declare p record;
begin
  for p in select tablename,policyname from pg_policies
    where schemaname='public' and tablename in ('employes','charges')
  loop
    execute format('drop policy %I on public.%I',p.policyname,p.tablename);
  end loop;
end $$;
alter table public.employes enable row level security;
alter table public.charges enable row level security;
revoke all on public.employes,public.charges from public,anon,authenticated;
-- L'interface peut afficher des identités de mouvement ; jamais de mot de passe.
grant select(id,nom,email,role,actif) on public.employes to authenticated;
create policy employes_lecture on public.employes for select to authenticated
using ((select my_security.current_employee_role()) = 'admin' OR
       (auth_user_id = (select auth.uid()) AND (select my_security.current_employee_role())='employe'));
-- Gestion des employés : service Auth côté serveur, non accessible directement
-- par les utilisateurs. Les anciens formulaires doivent être adaptés AVANT bascule.
grant select,insert,update,delete on public.charges to authenticated;
create policy charges_admin on public.charges for all to authenticated
using ((select my_security.current_employee_role())='admin')
with check ((select my_security.current_employee_role())='admin');
commit;
-- Vérifications obligatoires : anon/refus, compte non lié/refus, employé inactif/refus,
-- Siham lecture propre profil sans mot de passe, charges refusées,
-- Amine lecture et gestion charges. Vérifier les droits effectifs (y compris
-- grants de colonne historiques) et tester le flux d'administration Auth.
