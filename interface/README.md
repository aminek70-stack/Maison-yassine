# Interface Maison Yassine — proposition de développement

Branche isolée à comparer avec `developpement/securisation`. Ne pas déployer avant la validation de l'authentification et des droits d'accès côté Supabase.

- Navigation regroupée : Accueil, Ventes & livraison, Stock & produits, Pilotage.
- Tableau de bord : raccourcis vers les écrans existants (Amine : Tickets, Stock, Inventaire, Rentabilité ; Siham : Tickets, Ramassage, Stock, Articles).
- Menu lisible, titres mobiles dynamiques, zones tactiles plus grandes, indicateur de page active.
- Aucune opération métier ni requête de données modifiée par cette proposition. Les entrées et les conditions de rôle historiques sont conservées.

## Validation
- Syntaxe des scripts intégrés : valide pour les deux fichiers.
- Simulation des menus à 390 px et 1 280 px, avec rôles admin et employé : huit scénarios, mêmes entrées que la version d'origine.
- À faire sur une base isolée : connexion réelle, affichage sur mobile et poste caisse, navigation et vérification des parcours ventes, stock, retours, ramassage et étiquettes. Ne pas tester avec des écritures en production.
