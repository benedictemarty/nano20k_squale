# Essais, version 0.3.0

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
| Carte SD : FAT16 et FAT32, versions 1 et 2, SDHC, fichiers en morceaux, 63 fichiers | liste et contenu exacts |
| Carte SD absente, exFAT, CRC faux, chaîne coupée | signalés, la machine repart |
| Invasion choisie dans le menu, par S2, par le port série, puis au clavier USB | 0 point d'écart |
| Clavier USB simulé au niveau des fils : reconnaissance, 46 touches contre la table de Phosquale, menu, débranchement, manette | conforme |
| `MF100` tapé au clavier USB, machine entière | 0 point d'écart |

Les images de cartes viennent de `mkfs.vfat`, sont remplies par `tests/images_sd.py` et contrôlées par `fsck.vfat`. Le modèle de carte SD est écrit
d'après le même savoir que le lecteur : une vraie carte peut se comporter autrement.

Dans l'essai de la machine, tout passe par le port série simulé, à une vitesse plus grande que la vraie, et par un modèle de SDRAM qui contrôle
l'ordre des commandes et la fréquence du rafraîchissement.

Le clavier USB simulé contrôle les CRC, le bourrage et les adresses de l'hôte. Il ne dit rien des signaux électriques ni des claviers réels.
Pour Invasion, l'instant de l'appui compte : la comparaison envoie les mêmes touches aux mêmes images des deux côtés.

## Écart restant

Squale Intro : 1 200 à 1 650 points selon l'instant, tous vus dans le dernier chiffre du compteur, qui change sans cesse.
Hypothèse, non vérifiée : l'image HDMI suit le balayage et montre le chiffre à moitié tracé, alors que Phosquale donne l'image terminée.

Avec Technical Demo, ulx3s_squale 0.2.0 avait des écarts en faisant piloter le bus par le 6809 de Phosquale. Ici il n'y en a pas.

## Synthèse

yosys, nextpnr-himbaechel et gowin_pack d'OSS CAD Suite : 12 201 LUT4 (58 %), 2 848 bascules (18 %), 41 blocs BSRAM sur 46, les deux PLL.
Vitesse estimée : 46 MHz au moins pour 27 MHz demandés. Le fichier produit n'a pas été simulé après synthèse.

## À faire sur la vraie carte

1. `make prog` : les voyants 1 (battement) et 2 (en marche).
2. Image HDMI : l'écran accepte-t-il 624 lignes ? Couleurs, stabilité.
3. Invite du moniteur ; `tools/squale.py texte MF100`.
4. Cartouche Invasion : elle éprouve la SDRAM, le son et la manette.
5. Carte micro-SD : menu par S2, liste, chargement ; plusieurs marques de cartes ; retrait puis remise.
6. Prise USB câblée : sixième voyant, frappe, menu par F1 ; plusieurs claviers.
7. Une heure de marche, puis S1.
