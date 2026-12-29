# Essais, version 0.1.0

Tout est en simulation (Verilator). **Aucun essai sur une vraie carte.**

## Passés

| Essai | Résultat |
|---|---|
| 6809 contre celui de Phosquale : registres, écritures, durée | 3 000 000 instructions au hasard, 0 écart |
| SYNC, CWAI, NMI avant et après LDS | conformes à la fiche ; CWAI n'est pas comparé à Phosquale |
| Son de l'AY contre Phosquale | 2 100 000 pas, 0 écart |
| Codage TMDS | tout octet se décode, équilibre tenu |
| Machine entière, image prise sur la sortie vidéo : moniteur d'origine, `MF100`, SQLMON | 0 point d'écart |
| Technical Demo, SBASIC 2.37, VCCC 2025, 600 images | 0 point d'écart |
| Invasion : titre, puis partie en cours, 400 et 700 images | 0 point d'écart |

Dans l'essai de la machine, tout passe par le port série simulé, à une vitesse plus grande que la vraie, et par un modèle de SDRAM qui contrôle
l'ordre des commandes et la fréquence du rafraîchissement.

## Écart restant

Squale Intro : 1 200 à 1 650 points selon l'instant, tous vus dans le dernier chiffre du compteur, qui change sans cesse.
Hypothèse, non vérifiée : l'image HDMI suit le balayage et montre le chiffre à moitié tracé, alors que Phosquale donne l'image terminée.

Avec Technical Demo, ulx3s_squale 0.2.0 avait des écarts en faisant piloter le bus par le 6809 de Phosquale. Ici il n'y en a pas.

## Synthèse

yosys, nextpnr-himbaechel et gowin_pack d'OSS CAD Suite : 7 941 LUT4 (38 %), 1 437 bascules (9 %), 37 blocs BSRAM sur 46.
Vitesse estimée : 49 MHz au moins pour 27 MHz demandés. Le fichier produit n'a pas été simulé après synthèse.

## À faire sur la vraie carte

1. `make prog` : les voyants 1 (battement) et 2 (en marche).
2. Image HDMI : l'écran accepte-t-il 624 lignes ? Couleurs, stabilité.
3. Invite du moniteur ; `tools/squale.py texte MF100`.
4. Cartouche Invasion : elle éprouve la SDRAM, le son et la manette.
5. Une heure de marche, puis S1.
