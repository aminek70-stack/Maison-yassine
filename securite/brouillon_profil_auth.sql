-- BROUILLON DE TEST — NE PAS EXÉCUTER EN PRODUCTION.
-- Préparation de la liaison Auth -> employé existant, sans changer les IDs métier.
-- Pré-requis: sauvegarde indépendante, comptes Auth vérifiés et environnement de test.
begin;
alter table public.employes add column if not exists auth_user_id uuid unique references auth.users(id) on delete set null;
create or replace function public.my_employee_profile()
returns table(id uuid,nom text,email text,role text,actif boolean)
language sql stable security definer set search_path = ''
as $$
  select e.id,e.nom,e.email,e.role,e.actif
  from public.employes e
  where e.auth_user_id = (select auth.uid())
    and e.actif is true
    and e.role in ('admin','employe')
    and (select auth.uid()) is not null
$$;
revoke all on function public.my_employee_profile() from public, anon, authenticated;
grant execute on function public.my_employee_profile() to authenticated;
commit;
-- Ce brouillon n'est pas une sécurisation complète.
-- Les règles RLS, les accès par colonne et la gestion des employés doivent
-- être remplacés et testés avant toute mise en production. Aucun mot de passe
-- ni identifiant d'employé réel ne doit figurer dans ce dépôt public.
