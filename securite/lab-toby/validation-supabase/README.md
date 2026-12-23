# Validation Supabase réelle — 23 décembre 2026
Projet TEST séparé et gratuit créé avec validation du propriétaire, PostgreSQL 17.12. Migration du schéma synthétique de 11 tables et des politiques, sans données commerciales ni connexion à la production. Original Supabase Auth conservé. Le RPC ancien du laboratoire a été révoqué pour éviter un second parcours de création de tickets.

- 11/11 tables sous RLS ; aucun droit table anonyme.
- 19 assertions REST réussies (trois comptes fictifs, accès anonyme interdit, profil actif, compte non associé, coûts réservés au propriétaire, facture et stock, refus du total invalide, annulation idempotente).
- 8 assertions supplémentaires réussies (connexion répétée, charge fictive visible propriétaire/cachée gérante, article fictif créé sans coût dans la réponse, entrée/sortie de stock atomique, rejet d'une sortie trop élevée, stock correct). Le premier essai avec un champ calculé non autorisé a été rejeté comme prévu ; le payload autorisé est passé.
- Navigateur: réelle connexion Amine et Siham, création de ticket au comptoir à partir du code article, annulation, confirmation du stock initial restauré ; catalogue Siham sans coûts.
- Après les deux essais navigateur : 3 tickets fictifs annulés, 14 pièces, 8 mouvements, 11 tables RLS. Puis article supplémentaire et mouvements de stock du test arrivage.

## Reproduire exclusivement sur un projet de test
1. Générer SQL par `python generate-bootstrap.py > staging.sql`. Appliquer en une migration sur un public schema vide. Ne jamais utiliser en production ; ce script n'est pas une migration de la base existante.
2. Créer trois comptes Auth fictifs (admin, employe, non lié). Associer seulement les deux premiers à employes. Créer deux articles fictifs TEST-01 (stock 10, coût 30, vente 50) et TEST-02 (stock 4, coût 40, vente 70), puis une charge fictive Charge fictive TEST. Utiliser un fichier de config local privé (non commité) avec synthetic_only:true, url du projet TEST, clé publique, users (email @example.invalid, password, role 'admin'/'employe'/'unlinked').
3. Lancer `python test-rest.py private-config.json --synthetic-staging-only` puis `python test-stock.py private-config.json --synthetic-staging-only`. Effets réels sur les données fictives : ne pas exécuter sur production.

## Reste à traiter
L'analyse de sécurité Supabase signale 12 RPC SECURITY DEFINER intentionnellement accessibles aux comptes authentifiés (contrôles d'identité et de rôle testés, architecture à durcir par fonctions non exposées et wrappers contrôlés), ainsi que la protection de mots de passe compromis non activée. Ne pas considérer ces alertes résolues. Tester également consignations, imports Excel, inventaires, stock multi-opérations, restauration de sauvegarde et paramètres locaux. Préparer plan de retour arrière et obtenir validation distincte avant déploiement. Les identifiants des comptes et clés du projet de test ne figurent pas dans ce dépôt.
