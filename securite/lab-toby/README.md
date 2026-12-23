# Maison Yassine — Journal de sécurisation (laboratoire)

**Statut : prototype technique isolé, non déployable en production.** Ni Supabase live ni les deux interfaces utilisées en boutique ne sont modifiés. Le laboratoire reconstitue les 11 tables et leurs contraintes à partir du schéma observé le 23 décembre 2026. Il ne contient aucune ligne commerciale, aucune adresse de client ou d'employé, aucun mot de passe, ni aucune clé réelle.

## Exécuter localement
```sh
npm ci
npm test
```
Le script utilise PostgreSQL embarqué, PGlite 0.6.4 (moteur 19), dans une base éphémère. Le projet Supabase réel utilise PostgreSQL 17 : il restera donc à vérifier la migration sur un environnement Supabase isolé de même version avec Auth réel et PostgREST. L'authentification est simulée dans le laboratoire par des identités UUID fictives et le rôle PostgreSQL correspondant.

- `fixture-schema.sql` : schéma synthétique et anciennes politiques permissives à remplacer.
- `policy-lab.sql` : politiques de rôles, masquage par privilèges de colonnes, et fonctions atomiques de démonstration.
- `test-lab.mjs` : tests de permissions, de transactions et de rollback.

## Résultat de la séance du 23 décembre
15 tests exécutés, 15 réussis dans le laboratoire PostgreSQL. Les 11 tables interdisent les droits directs anonymes (lecture, insertion, mise à jour, suppression). Un compte absent ou désactivé ne voit pas les données. Siham ne reçoit ni mot de passe, ni prix d'achat, ni CMUP, ni charges. Le propriétaire peut consulter les coûts via fonctions contrôlées. L'accès d'un compte désactivé est retiré même si son jeton était déjà ouvert.

La réception de marchandise actualise quantité et mouvement ensemble, avec calcul CMUP côté serveur et sans le renvoyer à l'employé. Le test ticket crée facture, lignes, mouvement et sortie de stock en une transaction. Le manque de stock ou un échec volontaire pendant l'écriture annule l'opération entière.

## Ordre des travaux
1. Confirmer les droits métier pour chaque écran. L'employée peut saisir un coût reçu pour le calcul serveur mais ne peut pas accéder aux coûts historiques. Les opérations historiques sont conservées dans ce premier brouillon de droits, sauf les écritures directes sur les anciens champs privés.
2. Adapter **les deux clients** : les anciens `select('*')` et écritures directes des champs sensibles seraient refusés par ces règles. Les lectures et la gestion du coût propriétaire doivent passer via les nouveaux RPC, la consignation via calcul serveur.
3. Compléter les opérations de facturation atomiques selon les fonctions existantes : packs, remises, modifications, règlements, transport, retours, annulations, consignations et inventaires. Le RPC de création de ticket lab est limité à un scénario de test, pas une refonte complète. Une fois les fonctions atomiques prêtes, supprimer les écritures directes qui permettraient encore de contourner ces transactions.
4. Tester configuration Auth, création des deux comptes et séparation des rôles via l'API réelle dans une instance Supabase de test. Vérifier aussi la restauration de la sauvegarde sous PostgreSQL 17, les paramètres uniquement enregistrés dans les navigateurs et les sessions/révocations.
5. Intégrer et tester l'interface Prestige bleu Amine / rose Siham, création de ticket dans Tickets & ventes uniquement, en gardant toutes les fonctionnalités.
6. Valider les parcours complets, sauvegarde et retour arrière avant de prévoir une bascule. Ne pas fusionner ni exécuter le SQL sur la production avant ces validations et l'accord du propriétaire.
7. Ensuite : fiabiliser le stock et scanner, puis trésorerie et approvisionnement à 40–60 jours.
