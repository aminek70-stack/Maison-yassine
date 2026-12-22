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
