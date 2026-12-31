# Essais, version 0.11.0

## Sur une vraie Tang Nano 20K, le 2026-12-29

Image prise par un boîtier de capture HDMI (MS2109).

| Essai | Résultat |
|---|---|
| Chargement, image HDMI, moniteur d'origine, `MF100` par le port série | bon ; le boîtier accepte les 624 lignes |
| Menu à l'écran, sans carte SD | s'affiche, « pas de carte SD » |
| Carte micro-SD de 16 Go en FAT32, version 0.8.0, le 2026-12-31 | sans cartouche : « Aucun fichier .ROM ou .BIN » ; puis huit cartouches listées à côté d'autres fichiers, ignorés ; Invasion (28 Kio) et SqPoker (37 Kio) choisis dans le menu : écrans de titre |
| Cartouches, version 0.3.0 | terminal.rom (1 Kio) marche, Invasion (28 Kio) se bloque |
| Contrôle de la SDRAM (`tools/testram.py`), 0.3.0 puis 0.3.1 | bloqué, puis 7 minutes sans erreur affichée |
| Invasion, version 0.3.1 | titre, partie, manette 1 par le port série |
| Disquettes, version 0.6.0 | image de 320 Kio envoyée et vérifiée en 8,5 s, relue identique ; SQDOS démarre, écrit un fichier relu mot pour mot sur le PC, formate une disquette jugée bonne par l'outil de SQDOS |
| Image des disquettes, version 0.6.0 | Invasion : titre, scores, partie ; SQDOS : invite et `CAT` ; FLEX et Forth-83 : page d'accueil comme dans Phosquale, clavier compris (environ 20 s de démarrage) |
| Menu, version 0.7.0, chargement provisoire, commandé par le port série | s'ouvre, se ferme seul après 20 s, relance ; SQLMON puis SQMON choisis ; volume mesuré par HDMI : 6,1 dB de moins à 50 % qu'à 100 %, moyenne de -74 dB à 0 % |
| EF9365 et affichage, version 0.8.0, chargement provisoire | exemples `vitrine` et `flotte`, Squale Intro, menu, SQLMON 2026.8 : images bonnes |
| Poker de Phosquale 0.37.0, en cartouche, version 0.8.0 | titre, table, mise et donne |
| Imprimante, 0.10.0 (circuit chargé en mémoire volatile) | 69 caractères de `tests/imprime.asm` reçus sans faute ; `PLIST` de SBASIC 2.37 en texte et en page d'Epson |
| Terminal Minitel, choisi par F2, outil 0.9.1, carte 0.8.0 | page d'accueil de MiniPavi, le vrai serveur, reçue et affichée |
| Choix des fichiers du PC par F2, outil 0.9.0, carte 0.8.0 | essayé par l'utilisateur, qui le dit bon |
| Boutons S1 et S2, version 0.7.0 | essayés par l'utilisateur, qui les dit bons : menu, choix d'une ligne, volume, fermeture seule, relance |
| Cassette, version 0.5.0 | bande de 256 octets aux deux vitesses ; Invasion chargée et lancée par `E` en rapide |
| Enregistrement (commande `S`), 0.5.0 | 256 octets du moniteur relus identiques dans le WAV |
| Modem, 0.5.0 | terminal.rom et un serveur sur le PC : 342 caractères reçus sans faute, `salut` émis |
| Écriture en mémoire permanente, version 0.11.0, le 2026-12-31 | relue et vérifiée ; la carte redémarre dessus : les deux moniteurs, menu, TheHead depuis la micro-SD |
| Écriture en mémoire permanente, version 0.10.0, le 2026-12-31 | relue et vérifiée ; la carte redémarre dessus : moniteur, menu |
| Bagman 0.11.0 et TheHead 0.68.0 en disquette, version 0.10.0 | écran titre de Bagman ; première page de TheHead, dessin compris |
| SQMINITEL après une mémoire remplie de FF, version 0.10.0 | 0.13.0 : écran brouillé ; 0.13.1 : menu juste |
| Future 0.11.0, chargement provisoire, le 2026-12-31 | menu juste ; huit cartouches listées, Invasion lancée depuis la micro-SD ; liste de disquettes vide annoncée ; Bagman envoyé par le PC ; disquette marquée modifiée : avertissement, puis retirée au second choix. |
| Disquettes sur la micro-SD de 16 Go, future 0.11.0, le 2026-12-31 | « Bagman.imd » et « TheHead Hivernage français.imd » listées ; les deux démarrent ; Bagman mis dans le second lecteur sans relancer ; contenus relus identiques aux fichiers ; SQMINITEL 0.13.1 lancé |
| SQLBasic 0.9.0 en cartouche, version 0.10.0 | accueil, calcul, programme avec `USR` : résultats attendus |
| Démo SQLBasic, dessin et musique (`ARC`, `FILL`, `PLOT`, `SYMBOL`, `PLAY`), version 0.10.0, par le boîtier de capture | dessin attendu ; huit notes de do à do, 0,87 s ; en simulation, 0 point d'écart avec Phosquale |
| SQLBasic 0.9.0, `DATA`, `READ`, `RESTORE`, tableaux, version 0.10.0 | table des mois attendue |
| SQLBasic 0.9.0, `CLOAD` d'une bande faite dans Phosquale, version 0.10.0 | programme relu et exécuté ; le nom doit être écrit comme sur la bande, majuscules comprises, comme dans Phosquale |
| SQLBasic 0.9.0, `CSAVE` sur la carte, bande enregistrée par `squale.py clavier --enregistre`, version 0.10.0 | relue par la carte et par Phosquale ; courbe `PLOT TO` et `SIN` bonne |
| SQLBasic 0.9.0, `GOSUB` vers une étiquette, `PI`, version 0.10.0 | circonférences attendues |
| SQLBasic 0.9.0 sous FLEX, disquette envoyée par le PC, version 0.10.0 | fichier de 100 nombres écrit, relu, effacé, somme juste ; `SAVE` puis `LOAD` : même programme ; fichier retrouvé sur la disquette reprise par `sauver` |
| SQLBasic 0.9.0 sous FLEX, accès direct et tableau virtuel de 51 x 51 sur disquette, version 0.10.0 | justes ; cinq à six minutes pour le tableau, comme dans Phosquale |
| Écriture en mémoire permanente, version 0.8.0, le 2026-12-30 | relue et vérifiée ; la carte redémarre dessus : moniteur, menu, Invasion en cartouche |
| Écriture en mémoire permanente, version 0.7.0 | relue et vérifiée ; la carte redémarre dessus, moniteur et menu à l'écran ; Invasion envoyée puis relue identique |
| Écriture en mémoire permanente, version 0.6.0 | relue et vérifiée ; la carte redémarre dessus, lecteurs vides ; Invasion envoyée puis relue, 800 secteurs identiques ; après débranchement, la carte repart seule sur le moniteur, puis Invasion démarre depuis une disquette |
| Écriture en mémoire permanente, version 0.5.0 | relue et vérifiée ; la carte redémarre dessus, une cassette chargée puis réenregistrée est identique ; image non contrôlée, boîtier débranché |
| Écriture en mémoire permanente, version 0.4.0 | relue et vérifiée ; la carte redémarre dessus |
| Son par HDMI, version 0.4.0 | Invasion s'entend ; note de 437,5 Hz mesurée à 437,49998 Hz, sans coupure pendant une minute, image stable |

Cause de la panne de 0.3.0 : l'horloge de la SDRAM allait à sa broche par des fils ordinaires, d'où un retard et des lectures fausses. L'outil de synthèse
l'avait signalé (« Failed to route net ») et l'avertissement avait été jugé sans gravité, à tort. La broche produit maintenant l'horloge (ODDR), et `make`
s'arrête si ce message revient. Le retard lui-même n'a pas été mesuré. Le modèle de SDRAM de la simulation ne tient pas compte des retards.

Pas encore essayés en vrai : haut-parleur, clavier USB, autres écrans, longue durée.

## En simulation (Verilator)

| Essai | Résultat |
|---|---|
| 6809 contre celui de Phosquale : registres, écritures, durée | 3 000 000 instructions au hasard, 0 écart |
| EF9365 contre celui de Phosquale 0.33.0, à la période près : mémoire, registres, durées, arrêts en plein tracé avec changement de réglages | 20 000 commandes, 11 469 arrêts, 0 écart |
| Imprimante (`tests/imprime.asm`), deux moniteurs, branchée avant, après, ou machine relancée | 69 caractères, les mêmes que Phosquale ; écran identique |
| SYNC, CWAI, NMI avant et après LDS | conformes à la fiche ; CWAI n'est pas comparé à Phosquale |
| Son de l'AY contre Phosquale | 2 100 000 pas, 0 écart |
| ACIA 6850 contre celle de Phosquale | 60 000 000 cycles, 0 écart |
| Cassette lue aux deux vitesses, cassette écrite, modem, machine entière | mêmes écrans et mêmes octets que Phosquale |
| WD1770 contre celui de Phosquale, commandes, retards et formatages au hasard | 1 800 commandes, 333 512 676 cycles, 0 écart |
| Disquettes, machine entière : Invasion, SQDOS et deux lecteurs, FLEX et Forth-83 | 0 point d'écart, même contenu à la fin |
| Décodeur `.imd` (`make test-imd`), pas encore dans le circuit, contre Phosquale : 4 vraies images, puis 6 000 fichiers au hasard, sains, coupés ou abîmés | 0 écart ; TheHead décodé en 1,0 s à 27 MHz, un octet reçu tous les 48 cycles, comme de la carte SD |
| TheHead 0.68.0, disquette à deux faces, 750 images | 0 point d'écart |
| Bagman 0.11.0, disquette, 640, 700 et 750 images | l'image est celle que Phosquale montre deux images plus tard, 0 point d'écart alors ; à la même image, seul le personnage animé diffère. Cause du décalage non cherchée |
| Menu à l'écran, tous les états, contre le dessin attendu d'après Phosquale | 0 point d'écart |
| Codage TMDS | tout octet se décode, équilibre tenu |
| HDMI relu par un décodeur : annonces, gardes, codes de contrôle, horloge du son | 11 501 échantillons exacts et dans l'ordre |
| Machine entière, image prise sur la sortie vidéo : moniteur d'origine, `MF100`, SQLMON | 0 point d'écart |
| Squale Intro, Technical Demo, VCCC 2025, SqPoker, exemples `flotte` et `vitrine` de Phosquale, 600 images | 0 point d'écart, seconde copie des lignes comprise |
| SBASIC 2.37, 600 images, version 0.6.0 | 0 point d'écart |
| Invasion : titre, puis partie en cours, 400 et 700 images | 0 point d'écart |
| Carte SD : FAT16 et FAT32, versions 1 et 2, SDHC, fichiers en morceaux, 63 fichiers | liste et contenu exacts |
| Noms longs : de 5 à 255 lettres, accents, idéogrammes, morceaux manquants, somme fausse, fichier effacé juste avant | nom affiché exact, coupé à 32 lettres ; nom court si le long est abîmé |
| Disquettes `.imd` lues sur la carte SD simulée : 4 vraies images, secteurs compressés, fichiers faux ou coupés | même contenu et mêmes refus que l'outil du PC |
| Disquettes choisies dans le menu, machine entière : Invasion démarre, pendant que le PC écrit et relit la mémoire des disquettes | contenu identique, 0 point d'écart |
| Seconde disquette mise pendant que la machine démarre sur la première ; SQDOS, avec construction et écriture | contenus identiques, 0 point d'écart |
| Disquette modifiée remplacée ou retirée depuis le menu | avertissement, rien de perdu avant le second choix |
| Carte SD absente, exFAT, CRC faux, chaîne coupée | signalés, la machine repart |
| Invasion choisie dans le menu, par S2, par le port série, puis au clavier USB | 0 point d'écart |
| Clavier USB simulé au niveau des fils : reconnaissance, 46 touches contre la table de Phosquale, menu, débranchement, manette | conforme |
| Choix des fichiers du PC par F2, fausse carte et terminal simulé | conforme |
| `MF100` tapé au clavier USB, machine entière | 0 point d'écart |

Les images de cartes viennent de `mkfs.vfat`, sont remplies par `tests/images_sd.py` et contrôlées par `fsck.vfat`. Le modèle de carte SD est écrit
d'après le même savoir que le lecteur : une vraie carte peut se comporter autrement.

Dans l'essai de la machine, tout passe par le port série simulé, à une vitesse plus grande que la vraie, et par un modèle de SDRAM qui contrôle
l'ordre des commandes et la fréquence du rafraîchissement.

Le clavier USB simulé contrôle les CRC, le bourrage et les adresses de l'hôte. Il ne dit rien des signaux électriques ni des claviers réels.
Toute la suite passe aussi dans un clone neuf, avec le Phosquale public, donc SQLMON et les caractères libres.
Pour Invasion, l'instant de l'appui compte : la comparaison envoie les mêmes touches aux mêmes images des deux côtés.

## Écarts

Les 1 200 à 1 650 points de Squale Intro, notés jusqu'à la 0.7.1, ont disparu : Phosquale trace point par point depuis sa 0.30.0, et les deux font les caractères par colonnes.

La notice ne dit pas ce qui se passe dans deux cas, que chacun traite à sa façon et que l'essai écarte :

- une commande donnée pendant une autre : perdue ici ; Phosquale finit d'un coup le tracé en cours, puis la prend ;
- un pointillé changé en plein trait.

Les deux viennent du même auteur et de la même lecture de la notice : cet accord ne prouve pas la conformité à une vraie puce.

## Synthèse

yosys, nextpnr-himbaechel et gowin_pack d'OSS CAD Suite, version 0.8.0 : 17 144 LUT4 (82 %), 4 837 bascules (31 %), 46 blocs BSRAM sur 46, les deux PLL.
Vitesse estimée : 53 MHz pour 27 demandés. Le fichier produit n'a pas été simulé après synthèse.

## À faire sur la vraie carte

1. Un téléviseur et un moniteur : 624 lignes acceptées ?
2. Son d'Invasion au haut-parleur.
3. Carte micro-SD : liste, chargement ; plusieurs marques de cartes ; retrait puis remise.
4. Prise USB câblée : sixième voyant, frappe, menu par F1 ; plusieurs claviers.
5. Une heure de marche, puis S1.
