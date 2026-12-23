# Contrôle facturation — 23 décembre
Sur le projet TEST uniquement, six factures fictives ont été créées via API avec vrais comptes : caisse 100, banque 150, créance 200, transporteur 250 + port 20, un ticket caisse de 80 à supprimer et une créance 70 à annuler. Puis caisse corrigée à 120, suppression 80, annulation 70, règlement transporteur par virement et créance en espèces. Annulation finale de tous les tickets fictifs pour restaurer le stock initial.

13 assertions REST réussies ; les six indicateurs ont été recalculés par les fonctions extraites du code des deux interfaces sur les factures réellement retournées par TEST : 12 scénarios réussis (4 étapes plus deux cas limites pour chacun). Ordre des mesures : CA retenu HT, CA encaissé HT, créances TTC, chez transporteur TTC, banque TTC, caisse TTC.

| Étape | CA retenu | CA encaissé | Créances | Transporteur | Banque | Caisse |
|---|---:|---:|---:|---:|---:|---:|
| Avant correction | 580 | 330 | 270 | 270 | 150 | 180 |
| Après correction / suppression / annulation | 520 | 270 | 200 | 270 | 150 | 120 |
| Après règlement transporteur et créance | 720 | 720 | 0 | 0 | 420 | 320 |
| Après annulation des tests | 0 | 0 | 0 | 0 | 0 | 0 |

La règle historique du CA retenu est conservée (tickets payés + transporteur en attente non perdu ; créances impayées exclues). Le CA réellement encaissé des tickets est distinct et utilise la date de paiement, hors frais. Les sommes banque/caisse/transporteur incluent les frais du ticket (d'où 740 DH reçus TTC pour 720 DH de CA HT). Les tickets exclus volontairement, annulés et supprimés n'affectent plus les indicateurs financiers ; le colis à ramasser n'est pas encore dans la liste chez transporteur et le perdu est exclu. Les tableaux de bord distinguent tickets actifs, CA retenu et encaissé. Les rapports conservent l'ancienne règle CA avec libellé corrigé. La production et ses données sont inchangées. La règle de consignations dans le CA historique propriétaire reste à discuter séparément du CA factures.
