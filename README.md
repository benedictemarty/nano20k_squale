# nano20k_squale

Le **Squale d'Apollo 7**, ordinateur français de 1984, recréé dans le FPGA d'une carte **Sipeed Tang Nano 20K** (Gowin GW2AR-18).
La machine est écrite en Verilog et comparée, point par point et cycle par cycle, à l'émulateur [Phosquale](https://github.com/benedictemarty/Phosquale) du même auteur.

⚠️ Avertissement : ce programme est un programme généré par Claude Code sous la supervision d'un être humain : il a été utilisé pour améliorer, développer, rendre compatible ou traduire ce logiciel.

| | |
|---|---|
| ![Menu](docs/images/menu.png) | ![Invasion](docs/images/invasion.png) |
| ![SQDOS](docs/images/sqdos.png) | ![Moniteur d'origine](docs/images/moniteur.png) |

Images prises sur la sortie HDMI d'une vraie carte.

**Version 0.10.0.** Essayé **sur une vraie carte** : image et son HDMI, cartouches, cassettes et disquettes envoyées par le PC, menu, boutons ; modem avec un serveur local et MiniPavi.
Essayé **en simulation seulement** : clavier et manette USB, haut-parleur.

| Fait | Absent |
|---|---|
| 6809 à 875 kHz, EF9365, 16 couleurs, 60 Kio de mémoire vive | cassette, disquettes, modem et imprimante sans PC |
| moniteur d'origine et SQLMON, au choix dans le menu | crayon lumineux, manette 2 |
| cartouches jusqu'à 64 Kio, par le PC ou sur micro-SD | instantanés |
| cassette en lecture et écriture, modem, imprimante, par le PC | |
| deux lecteurs de disquettes (WD1770), images `.imd` et `.dsk` envoyées par le PC | |
| clavier ou manette USB, sur une prise à ajouter | |
| image HDMI 576p, son par HDMI et sur la prise haut-parleur | |

- [Démarrer](#démarrer)
- [Utiliser](#utiliser) : [menu](#menu-à-lécran), [depuis le PC](#depuis-le-pc), [cassettes](#cassettes), [disquettes](#disquettes), [modem](#modem), [imprimante](#imprimante), [micro-SD](#cartouches-et-disquettes-sur-micro-sd), [clavier USB](#clavier-ou-manette-usb)
- [Essais](#essais)
- [Dépannage](docs/DEPANNAGE.md), [architecture](docs/ARCHITECTURE.md), [matériel](docs/MATERIEL.md), [résultats des essais](docs/ESSAIS.md), [plan](docs/AGILE_PLAN.md), [décisions](docs/adr)

## Démarrer

### Ce qu'il faut

- une Tang Nano 20K, un câble USB-C **de données**, un écran HDMI et son câble ;
- un PC sous Linux (rien n'a été essayé sous Windows ni macOS) ;
- [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) dans `~/oss-cad-suite`, sinon `make OSS=dossier` (essayé avec la version 20260726) ;
- [openFPGALoader](https://github.com/trabucayre/openFPGALoader) et ses règles udev ;
- `gcc`, `make`, `xxd`, Python 3 et `pyserial` ;
- pour les essais : Verilator 5, `mkfs.vfat` et `fsck.vfat` ; pour voir la carte sur le PC : ffmpeg.

### Construire

Phosquale doit être à côté, dans `../Phosquale` (sinon `make PHOSQUALE=dossier`). Le moniteur, les caractères et la police du menu y sont lus : ils ne sont pas dans ce dépôt.

```sh
git clone https://github.com/benedictemarty/Phosquale.git
git clone https://github.com/benedictemarty/nano20k_squale.git
make -C Phosquale rom/moniteur.bin cartouches/invasion.rom cartouches/terminal.rom cassettes/invasion.wav disquettes/invasion.imd exemples
cd nano20k_squale
make                      # build/nano20k_squale.fs, en 6 minutes environ
```

Sans rien d'autre, la machine démarre sur **SQLMON**, moniteur libre, avec les caractères libres de Phosquale. Pour le moniteur d'origine SQMON V2R1 et les vrais caractères
de l'EF9365, placer `sqmon_2r1.bin` et `charset_ef9365.rom` dans `Phosquale/roms` ; le README de Phosquale dit où les trouver.
Le moniteur d'origine est alors celui de départ ; `make MONITEUR=libre` garde SQLMON au départ.

### Charger dans la carte

```sh
make prog                 # essai : perdu quand on débranche
make flash                # pour de bon : la carte démarre dessus, même sans PC
```

**`make flash` remplace le programme que contient la carte.** Pour en garder une copie avant : `openFPGALoader -b tangnano20k --dump-flash --file-size 8388608 copie.bin`.

L'écran affiche le moniteur du Squale. Puis, pour un premier jeu :

```sh
python3 tools/squale.py cartouche ../Phosquale/cartouches/invasion.rom
python3 tools/squale.py clavier           # 1 pour jouer, flèches, Tab pour tirer, Ctrl-] pour quitter
```

`build/exemples/vitrine.rom` et `flotte.rom`, dans Phosquale, montrent des sprites et des tracés rapides.
[SqPoker](https://github.com/benedictemarty/SqPoker), cloné à côté puis construit par `make`, est un vidéo-poker.

## Utiliser

Écran sur la prise HDMI (image et son), câble USB vers le PC ; un petit haut-parleur sur le connecteur prévu est possible en plus.
Sans écran libre, `tools/ecran.sh` montre la carte dans une fenêtre du PC, par un boîtier de capture HDMI MS2109. Le bouton **S1** relance la machine, **S2** ouvre le menu.

Voyants, dans l'ordre : battement, machine en marche, cartouche, réception série, cassette ou disquette, clavier ou manette USB.

### Menu à l'écran

Il a la présentation du menu F1 de Phosquale. On l'ouvre par **S2**, par F1 au clavier USB, ou par F1 dans `squale.py clavier`.

| | Bouton S2 | Clavier ou manette |
|---|---|---|
| ligne suivante | appui court | haut, bas |
| activer | tenu 0,7 s | Entrée ou tir |
| changer une valeur | tenu 0,7 s | gauche, droite |
| revenir, fermer | seul, après 20 s | Échap |

- **ROM** : passe d'un moniteur à l'autre ; la machine est relancée. Sans le moniteur d'origine à la construction, les deux sont SQLMON.
- **Cartouche** : liste de la carte micro-SD ; `Retirer` enlève celle en place.
- **Magnétophone** : Entrée rembobine. **Lecture accélérée** : 16 fois plus vite. **Volume** : de 0 à 100 %, HDMI et haut-parleur.
- **Disquette 1 et 2** (à partir de la 0.11.0) : liste des `.imd` de la carte micro-SD. Entrée met la disquette ; pour la première, la machine redémarre dessus et la cartouche est retirée.
  Droite la met sans relancer, pour un programme qui en demande une autre. Si le Squale a écrit sur celle en place, le menu prévient ; recommencer accepte de perdre les changements.
- Cassette et modem : le menu montre leur état ; ils se commandent [depuis le PC](#depuis-le-pc), dont la carte ne voit pas les fichiers.

La machine continue de tourner derrière. Volume et moniteur reviennent à leur valeur de départ quand on éteint la carte.

### Depuis le PC

| Commande de `python3 tools/squale.py` | Effet |
|---|---|
| `cartouche FICHIER` | charge une cartouche et relance ; environ 6 s pour 64 Kio |
| `retirer` | retire la cartouche et relance |
| `relance` | relance |
| `texte 'MF100'` | tape un texte ; `\r` pour la touche Ret |
| `clavier` | clavier et manette 1 : flèches, Tab pour le tir ; F1 menu ; **F2 fichiers du PC** ; F7 rembobine ; Ctrl-] quitte |
| `cassette BANDE.wav`, `rembobiner` | voir [Cassettes](#cassettes) |
| `disquette`, `sauver`, `ejecter` | voir [Disquettes](#disquettes) |

Port par défaut `/dev/ttyUSB1`, sinon `--port` avant la commande. Ce qui est envoyé est perdu à l'extinction.
Un terminal ne signale pas le relâchement des touches : les flèches sont tenues 0,6 s, ce qui est peu commode pour jouer.

**F2, dans `clavier`,** donne la liste des cartouches, cassettes et disquettes de `../Phosquale` et `../SqPoker`, et de SQMINITEL, Bagman et TheHead s'ils sont à côté (ou de `--dossier DOSSIER`, à répéter au besoin).
Taper un numéro ou le chemin d'un fichier, puis Entrée : la carte le reçoit et démarre dessus. Pour une disquette ou une cassette, la cartouche en place est retirée.
S1 et S2 sauvent la disquette du lecteur 1 ou 2 dans le dossier courant. Si le Squale a écrit sur la disquette à remplacer, l'outil demande d'abord quoi en faire.

### Cassettes

```sh
python3 tools/squale.py cassette ../Phosquale/cassettes/invasion.wav --rapide    # puis E dans le moniteur : charge et lance ; C charge seulement
python3 tools/squale.py rembobiner                                              # ou F7 dans « clavier »
python3 tools/squale.py clavier --enregistre sauvegarde.wav                     # puis S, trois adresses, pour enregistrer ; ou CSAVE en BASIC
```

Sans `--rapide`, la bande va à la vitesse d'époque : plus de quatre minutes pour Invasion. La lecture part quand le Squale écoute.
Relancer la machine rembobine ; éteindre la carte efface la bande. Le fichier enregistré est complet une fois l'outil quitté. Seules les bandes à 1 200 bauds, 8 bits et 2 arrêts passent.

### Disquettes

```sh
python3 tools/squale.py disquette ../Phosquale/disquettes/invasion.imd --demarre
python3 tools/squale.py disquette autre.imd --lecteur 1       # second lecteur ; --protege : en lecture seule
python3 tools/squale.py sauver copie.imd --lecteur 1          # garde ce que le Squale a écrit
python3 tools/squale.py ejecter --lecteur 1
```

**Ce que le Squale écrit reste dans la carte : sans `sauver`, l'éteindre l'efface.** Le fichier d'origine ne change jamais, sauf `sauver` dessus avec `--remplace`.
Une disquette modifiée n'est pas remplacée sans `--jette`. Les lecteurs 0 et 1 sont « Disquette 1 » et « Disquette 2 » dans le menu.
FLEX, Forth-83 et SQDOS fonctionnent. FLEX met une vingtaine de secondes à démarrer ; dans SQDOS, attendre l'invite avant de taper.

### Modem

Dans `squale.py clavier`, F2 puis M choisit le serveur ; F2 charge ensuite un terminal, par exemple `terminal.rom`. Ou, directement :

```sh
python3 tools/squale.py cartouche ../Phosquale/cartouches/terminal.rom
python3 tools/squale.py clavier --modem HOTE:PORT
```

![MiniPavi sur la carte](docs/images/minitel.png)

La carte n'a pas d'accès au réseau : le PC appelle pour elle, quand un programme du Squale prend la ligne. 1 200 bauds en réception, 75 en émission.
**Rien n'est chiffré** : ne pas y taper de mot de passe.

### Imprimante

Elle est branchée tant que `squale.py clavier` est ouvert. Ce que le Squale imprime (`PLIST` en SBASIC, `P,CAT` sous FLEX) arrive dans
`squale-imprimante-DATE.txt`, dans le dossier où l'outil a été lancé ; le fichier n'est créé qu'au premier caractère.

```sh
python3 tools/squale.py clavier --imprimante listing.txt    # ajouté au fichier
python3 tools/squale.py clavier --imprimante page.png       # pages d'une Epson FX-80 : page-001.png...
```

Outil fermé, ou pendant F2, un programme qui imprime attend, comme devant une imprimante éteinte ; il reprend ensuite.

### Cartouches et disquettes sur micro-SD

Essayé avec une vraie carte de 16 Go en FAT32. Copier les fichiers `.ROM` ou `.BIN` (64 Kio au plus) à la racine d'une carte en FAT32 ou FAT16 ;
exFAT, fréquent au-delà de 32 Go, n'est pas lu. Les noms sont montrés jusqu'à 32 lettres (avant la 0.11.0 : seulement les noms courts, 8 + 3 lettres), et 63 fichiers au plus.

À partir de la 0.11.0, essayé en simulation seulement : les disquettes `.imd` y sont lues telles quelles et se choisissent dans le [menu](#menu-à-lécran), 63 au plus aussi.
Rien n'est écrit sur la micro-SD : ce que le Squale écrit reste dans la carte jusqu'à `squale.py sauver`. Les `.dsk` ne sont pas lus ; `squale.py` sait les envoyer.

### Clavier ou manette USB

Pas encore essayé avec un vrai clavier. La carte n'a pas de prise pour cela : il faut en câbler une, avec deux résistances ([docs/MATERIEL.md](docs/MATERIEL.md)).
Un appareil à la fois, à basse vitesse (1,5 Mbit/s), sans concentrateur. Le sixième voyant s'allume quand il est reconnu.

| Touche (AZERTY) | Effet |
|---|---|
| lettres, chiffres, signes, flèches, Shift, Ctrl, Verr. Maj. | comme dans Phosquale, à la gravure ; `<` donne le point |
| pavé numérique 8, 2, 4, 6 et 0 | manette 1 et tir |
| F1 ; flèches, Entrée, Échap | menu |
| F5 | relance la machine |

Le Squale démarre verrouillé en majuscules : appuyer une fois sur Shift avant de taper des chiffres. Une manette USB sert de manette 1.

## Essais

```sh
make tests                                       # tout ; environ une heure, surtout la machine entière
make lint test-cpu test-ay test-menu test-usb    # une partie seulement ; liste des cibles dans le Makefile
make demos DEMOS="demo.rom" FRAMES=600 KEYS=1    # écart avec Phosquale sur un programme animé, image dans build/
```

Chaque circuit est comparé à celui de Phosquale, puis la machine entière : même écran, mêmes octets sur cassette, même contenu de disquette.
Résultats et limites : [docs/ESSAIS.md](docs/ESSAIS.md). Les essais dont le fichier manque (Invasion, moniteur) sont sautés, et le disent.

## Licence et remerciements

[EUPL-1.2](LICENSE), sauf `third_party/usb_hid_host` : [usb_hid_host](https://github.com/nand2mario/usb_hid_host) de nand2mario, Apache 2.0.

- Phosquale, du même auteur, sert de référence et prête son code aux outils (cassettes, disquettes) et aux essais.
- Le brochage vient de la documentation de Sipeed et de MiSTeryNano.
- La chaîne de construction est entièrement libre : Yosys, nextpnr et Apicula.

Le Squale est une création d'Apollo 7. Ce projet est indépendant de ses auteurs. Aucune ROM d'origine n'est dans ce dépôt.
