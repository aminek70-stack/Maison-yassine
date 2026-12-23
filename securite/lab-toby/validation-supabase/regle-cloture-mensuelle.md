# Règle validée par Amine — date de facturation
23/12/2026 : une créance facturée en novembre et encaissée en décembre est comptée au CA de novembre. Le règlement apparaît dans les encaissements de décembre uniquement. Le CA factures de novembre ne change pas au règlement, car la créance valide est reconnue dès l'émission. Les encaissements (trésorerie) sont présentés séparément, à la date réelle de paiement ; les annulations/suppressions et exclusions ne contribuent pas au CA. Règle commune aux deux interfaces, rapports, rentabilité et export des ventes. La règle comptable de consignation est distincte.

Test REST réel sur TEST : facture fictive 300 DH du 18/11/2026, règlement espèces 23/12/2026, date d'émission et montant inchangés ; annulation finale et stock restitué. 7 assertions REST réussies, 4 calculs mensuels réussis à partir des réponses réelles (avant/après sur Amine et Siham).
| | CA novembre | CA décembre | Encaissements novembre | Encaissements décembre | Créance restante |
|---|---:|---:|---:|---:|---:|
| Avant paiement | 300 | 0 | 0 | 0 | 300 |
| Après paiement | 300 | 0 | 0 | 300 | 0 |

Les 12 scénarios précédents sont aussi revérifiés selon cette nouvelle règle : CA avant correction 850 DH, après correction/annulation/suppression 720 DH, après paiements 720 DH, après annulation finale 0 DH ; les quatre autres soldes sont inchangés. Cette nouvelle règle remplace les chiffres de CA retenu antérieurs dans phase-facturation.md. Aucune modification de production.
