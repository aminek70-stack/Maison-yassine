# Sécurisation Maison Yassine — chantier en cours

Branche de développement uniquement. Ne pas fusionner vers main et ne pas exécuter le SQL en production.

## Livré dans ce brouillon
- Connexion Supabase Auth partagée par les deux interfaces ; contrôle du profil employé, rôle et état actif ; pas de compte admin fictif.
- Correspondance avec les IDs historiques des employés via le futur champ auth_user_id.
- Données employés chargées sans mot de passe dans le chargement initial.
- Validation de syntaxe des scripts intégrés et 8 tests simulés de l'authentification.

## Avant mise en production (obligatoire)
1. Sauvegarde externe privée et restauration de test. Ne jamais déposer les données dans ce dépôt public.
2. Créer les comptes Auth et lier les identifiants existants sans remplacer les IDs métier ; pas de conservation des anciens mots de passe en clair.
3. Remplacer réellement les politiques RLS permissives, les droits anonymes et les autorisations par colonne ; préserver toute opération métier autorisée. Siham ne doit pas recevoir CMUP/prix achat, marges et charges ; adapter ses écrans et ses écritures via accès contrôlés.
4. Remplacer les opérations historiques de création/modification des mots de passe employés par un flux Auth de gestion des comptes sécurisé ; conserver l'administration des employés.
5. Tester sur base isolée : tickets, remises, retours, annulations, stocks, inventaire, import, étiquettes, consignations, rapports, charges, ramassage, fournisseurs, rôles et accès direct API. Vérifier pagination et transactions.
6. Prévoir une bascule coordonnée et un retour arrière avant de fermer les anciens accès. Les deux applications de production restent inchangées à ce stade.

Le prototype n'est pas sécurisé tant que les politiques serveur ne sont pas remplacées. Le fichier SQL est une préparation de profil, pas une migration de production.

## Avancement du 23 décembre 2026
- Sauvegarde privée externe : réimportation locale en mémoire (SQLite, **pas PostgreSQL**) des 11 tables, 2 472 lignes, 24 contraintes reproduites dont les clés étrangères ; 0 violation de FK, contrôle d'intégrité OK. Le test ne valide pas les types, fonctions, politiques, triggers ni la restauration PostgreSQL complète. Aucune donnée de sauvegarde dans GitHub.
- `data-access.js` : pagination du chargement initial et détection des erreurs.
- `supabase/functions/manage-employees/index.ts` : brouillon de l'administration Auth côté serveur. Vérifie le jeton auprès de Supabase puis le rôle admin actif dans employes ; clé de service uniquement dans les secrets serveur. Création, édition, changement de mot de passe, activation/désactivation. Aucun mot de passe stocké dans employes. L'adresse doit être contrôlée avant création/édition (confirmation manuelle par l'administrateur). Les deux écrans appellent ce service, sans écriture directe dans employes ; champ de mot de passe masqué. La vérification syntaxique des deux HTML est passée et tout le code hors renderEmployes est identique à la révision de test précédente.
- Ne pas déployer ce service seul : des droits directs permissifs sur employes permettraient de contourner son contrôle de rôle. Configurer MY_ALLOWED_ORIGINS, tester le runtime Edge, la version SDK, les échecs partiels Auth/DB, les accès concurrents, le compte historique lié, la révocation d'accès après désactivation et changement de rôle. Ce brouillon n'a pas été exécuté sur Supabase. La confirmation manuelle de l'adresse doit être organisée avant création.
- Les opérations historiques repérées sur les 11 tables sont recensées ci-dessous ; elles servent de couverture minimale, pas de preuve des droits à accorder à Siham. En particulier les champs de coût dans les écritures de consignation nécessitent un calcul serveur.
 
| Table | Accès observés Amine | Accès observés Siham |
|---|---|---|
| articles | lecture, création, modification/archivage | lecture, création, modification, suppression |
| factures | lecture, création, modification, suppression | idem |
| facture_lignes | lecture, création, suppression | idem |
| mouvements_stock | lecture, création, suppression | lecture, création |
| fournisseurs | lecture, création, modification, suppression | idem |
| consignataires | lecture, création | idem |
| consignations | lecture, création, modification, suppression | idem |
| consignation_lignes | lecture, création, modification, suppression | idem |
| consignation_paiements | lecture, création, suppression | idem |
| charges | lecture, création, suppression | aucune |
| employes | lecture, gestion via service admin | profil autorisé uniquement ; gestion admin inaccessible à Siham |
 
Tests indispensables : aucun accès anonyme aux tables, aucun accès pour compte inactif/non lié, aucune lecture de coût/marge/charge ni modification des rôles par Siham via API, aucune régression des tickets, retours, stock, consignations, fournisseurs et rapports. Ne pas fusionner ni modifier la base live avant validation de ces tests.
