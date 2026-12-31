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
| E14 | Disquettes lues sur micro-SD, sans PC ; noms longs | tout est fait en simulation ; reste l'essai sur la vraie carte |

## E14 : disquettes sur micro-SD

But : lancer Bagman, TheHead, SQDOS ou FLEX depuis le menu, sans PC.

La carte lit directement les fichiers `.imd`, sans conversion par le PC. Le format se lit d'un bout à l'autre sans retour en arrière : la carte range chaque secteur à mesure dans le format qu'elle garde déjà en SDRAM (voir `rtl/wd1770.v`).
Deux points à traiter : un secteur noté « même octet partout » en donne 128 à 1 024 à écrire pour un seul lu, donc la lecture de la carte SD doit pouvoir attendre (775 des 2 548 secteurs de TheHead) ; les pistes absentes du fichier doivent être vidées.
Les `.dsk` (FLEX, sans description des pistes) ne sont pas lus : le PC sait les changer en `.imd`.

Contrainte : les 46 blocs de mémoire interne (BSRAM) sont tous pris en 0.10.0. Les nouveaux noms et textes du menu devront tenir dans les blocs existants ou dans la logique, où il reste de la place (bascules occupées à 31 %).

| Histoire | Fini quand | État |
|---|---|---|
| US-1 Étude et ADR 0010 : décodeur `.imd`, place dans le circuit, contrôle d'un fichier abîmé | ADR accepté | [fait](adr/0010-disquettes-micro-sd.md) |
| US-2 Décodeur `.imd` en Verilog | contenu identique à celui de `tools/disquette.c` : images de Phosquale, Bagman, TheHead, images au hasard, fichiers coupés ou faux refusés | fait (`rtl/imd.v`) |
| US-3 La carte lit un `.imd` de la micro-SD et le met dans le lecteur 1 ou 2 | contenu relu identique, en simulation puis en vrai | fait en simulation, machine entière ; reste l'essai en vrai |
| US-4 Je choisis la disquette dans le menu et la machine démarre dessus | menu sans écart avec le dessin attendu ; Bagman et TheHead démarrés en vrai | fait en simulation (Invasion, SQDOS) ; reste l'essai en vrai |
| US-5 Une disquette sur laquelle le Squale a écrit n'est pas remplacée sans prévenir | essai automatique, puis en vrai | fait en simulation ; reste l'essai en vrai |
| US-6 Je vois les noms longs des fichiers, jusqu'à 32 caractères, cartouches comprises | listes FAT16 et FAT32 exactes ; nom court si le long manque ou est abîmé ; toujours 46 blocs de mémoire | fait en simulation, synthèse à 46 blocs, 86 % de la logique et 52 MHz ; reste l'essai en vrai |

Hors de l'épopée : écrire sur la micro-SD. Ce que le Squale écrit reste dans la carte jusqu'à `squale.py sauver`. Les cassettes sur micro-SD ne sont pas prévues non plus.

Fini veut dire : essais automatiques passés, écran comparé à Phosquale, écarts notés, version enregistrée.
À partir de E4, rien n'est dit « fait » sans essai sur la vraie carte.
