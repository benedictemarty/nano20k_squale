# ADR 0009 : EF9365 par colonnes, seconde copie des lignes

Date : 2026-12-29. État : accepté.

## Contexte

Depuis sa 0.30.0, Phosquale trace point par point. L'EF9365 d'ici le faisait déjà, mais par lignes pour les caractères, et X et Y gardaient leur valeur de départ jusqu'à la fin.
Chaque ligne du Squale est affichée deux fois en HDMI. La seconde copie était relue en mémoire 32 µs plus tard : elle pouvait montrer un tracé plus avancé.

## Décision

- Caractères par colonnes, l'une en montant, la suivante en descendant ; X et Y suivent le tracé ; CSIZE est retenu au départ. C'est la supposition de Phosquale, tirée des dessins de la notice.
- La seconde copie répète la première, gardée dans 256 x 4 bits de mémoire répartie : les 46 blocs du FPGA sont pris.
- L'EF9365 est comparé à celui de Phosquale à chaque période (`make test-ef`), d'après le banc de ulx3s_squale. La correction de l'affichage vient aussi de ce projet.

## Conséquences

- Plus aucun écart connu avec Phosquale sur les programmes animés essayés.
- Une commande donnée pendant une autre reste perdue : la finir d'un coup, comme Phosquale, est impossible dans un circuit.
