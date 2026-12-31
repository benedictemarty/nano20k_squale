# Plan agile

| Épopée | Contenu | État |
|---|---|---|
| E1 | 6809 en Verilog, exact au cycle contre Phosquale | fait en simulation (0.1.0) |
| E2 | Machine : SDRAM, carte mère, son, cartouche, clavier série | fait en simulation (0.1.0) |
| E3 | HDMI, I2S, synthèse avec les outils libres | fichier produit, vitesse tenue (0.1.0) |
| E4 | Vraie carte : image, son, SDRAM, port série | en cours : image, SDRAM, port série, Invasion, son HDMI bons ; reste dans ESSAIS.md |
| E5 | Carte SD : cartouches, menu | fait (0.2.0), essayé sur la vraie carte le 2026-12-31 |
| E6 | Clavier ou manette USB branchés sur la carte | fait en simulation (0.3.0) |
| E7 | Cassette, modem et ACIA 6850 | fait, essayé sur la vraie carte (0.5.0) |
| E8 | Disquettes (WD1770) | fait, essayé sur la vraie carte (0.6.0) |
| E9 | Son par HDMI | fait, essayé sur la vraie carte (0.4.0) |
| E10 | Menu avec la présentation de Phosquale : moniteur, volume, états | fait, essayé sur la vraie carte par le port série (0.7.0) |
| E11 | Suivre Phosquale 0.33.0 : EF9365 point par point, SQLMON 2026.8 | fait, essayé sur la vraie carte (0.8.0) |
| E12 | Choix des fichiers du PC sans quitter le clavier | fait, essayé sur la vraie carte (0.9.0) |
| E13 | Imprimante, reçue par le PC | fait, essayé sur la vraie carte (0.10.0) |
| E14 | Disquettes lues sur micro-SD, sans PC | à faire |

## E14 : disquettes sur micro-SD

But : lancer Bagman, TheHead, SQDOS ou FLEX depuis le menu, sans PC.

Piste retenue pour l'étude : le PC prépare une fois le fichier avec `tools/disquette.c`, au format que la carte garde déjà en SDRAM (1 032 192 octets par disquette, voir `rtl/wd1770.v`). La carte n'a plus qu'à le recopier : aucun décodage d'`.imd` en Verilog.

Contrainte : les 46 blocs de mémoire interne (BSRAM) sont tous pris en 0.10.0. Les nouveaux noms et textes du menu devront tenir dans les blocs existants ou dans la logique, où il reste de la place (bascules occupées à 31 %).

| Histoire | Fini quand |
|---|---|
| US-1 Étude et ADR 0010 : format, extension, place dans le circuit, contrôle d'un fichier abîmé | ADR accepté |
| US-2 Je prépare une disquette pour la micro-SD : `squale.py convertir IMAGE` | aller-retour identique avec les images de Phosquale, Bagman et TheHead |
| US-3 La carte lit ce fichier et le met dans le lecteur 1 ou 2 | contenu relu identique, en simulation puis en vrai ; fichier coupé ou faux refusé |
| US-4 Je choisis la disquette dans le menu et la machine démarre dessus | menu sans écart avec le dessin attendu ; Bagman et TheHead démarrés en vrai |
| US-5 Une disquette sur laquelle le Squale a écrit n'est pas remplacée sans prévenir | essai automatique, puis en vrai |

Hors de l'épopée : écrire sur la micro-SD. Ce que le Squale écrit reste dans la carte jusqu'à `squale.py sauver`. Les cassettes sur micro-SD ne sont pas prévues non plus.

Fini veut dire : essais automatiques passés, écran comparé à Phosquale, écarts notés, version enregistrée.
À partir de E4, rien n'est dit « fait » sans essai sur la vraie carte.
