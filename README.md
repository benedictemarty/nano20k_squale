# nano20k_squale

Le Squale d'Apollo 7 (1984) sur carte Sipeed Tang Nano 20K (FPGA Gowin GW2AR-18), avec l'émulateur Phosquale pour référence.

⚠️ Avertissement : ce programme est un programme généré par Claude Code sous la supervision d'un être humain : il a été utilisé pour améliorer, développer, rendre compatible ou traduire ce logiciel.

**Version 0.7.0** : la machine démarre, emploie des cartouches, cassettes et disquettes envoyées par le PC et appelle par modem, **sur une vraie carte**, avec l'image et le son par HDMI. La carte micro-SD, le clavier USB et le haut-parleur n'ont encore été essayés qu'**en simulation**.

| Fait | Absent |
|---|---|
| 6809 à 875 kHz, EF9365, 16 couleurs, 60 Kio de mémoire vive | cassette, disquettes et modem sans PC |
| moniteur d'origine et SQLMON, au choix dans le menu | |
| cartouches jusqu'à 64 Kio sur micro-SD, menu à l'écran comme dans Phosquale | crayon lumineux, imprimante |
| cassette en lecture et écriture, modem, par le PC | |
| deux lecteurs de disquettes (WD1770), images `.imd` et `.dsk` envoyées par le PC | |
| clavier ou manette USB, sur une prise à ajouter | |
| image HDMI 576p, son par HDMI et sur la prise haut-parleur | |

## Construire et charger

Il faut [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) dans `~/oss-cad-suite` (sinon `make OSS=...`), openFPGALoader, et Phosquale dans `../Phosquale`.

```sh
make                      # build/nano20k_squale.fs
make MONITEUR=libre       # démarre sur SQLMON ; « origine » par défaut si roms/sqmon_2r1.bin est dans Phosquale
make prog                 # charge jusqu'à l'extinction ; make flash : écrit pour de bon
```

Le moniteur, les caractères et la police du menu sont inclus dans le fichier `.fs` : ils ne sont pas dans ce dépôt, mais lus dans Phosquale.

## Utiliser

Écran sur la prise HDMI (image et son), câble USB vers le PC ; un petit haut-parleur sur le connecteur prévu est possible en plus.
Sans écran libre : `tools/ecran.sh` montre la carte dans une fenêtre du PC, par un boîtier de capture HDMI MS2109.
 Le bouton S1 relance la machine.

### Cartouches sur micro-SD

Copier les fichiers `.ROM` ou `.BIN` (64 Kio au plus) à la racine d'une carte en FAT32 ou FAT16. exFAT, fréquent au-delà de 32 Go, n'est pas lu.
Dans le menu (ci-dessous), `Cartouche` donne la liste ; `Retirer` enlève celle en place. Seuls les noms courts (8 + 3 lettres) sont montrés, et 63 fichiers au plus.

### Menu à l'écran

Il a la présentation du menu F1 de Phosquale. On l'ouvre par **S2**, par F1 au clavier USB, ou par F1 dans `squale.py clavier`.

| | Bouton S2 | Clavier ou manette |
|---|---|---|
| ligne suivante | appui court | haut, bas |
| activer | tenu 0,7 s | Entrée ou tir |
| changer une valeur | tenu 0,7 s | gauche, droite |
| revenir, fermer | seul, après 20 s | Échap |

- **ROM** : passe du moniteur d'origine (SQMON V2R1) à SQLMON et retour ; la machine est relancée.
- **Magnétophone** : Entrée rembobine. **Lecture accélérée** : 16 fois plus vite. **Volume** : de 0 à 100 %, HDMI et haut-parleur.
- Cassette, disquettes et modem : le menu montre leur état ; ils se commandent depuis le PC.

La machine continue de tourner derrière. Volume et moniteur reviennent à leur valeur de départ quand on éteint la carte.

### Clavier ou manette USB

La carte n'a pas de prise pour cela : il faut en câbler une, avec deux résistances ([docs/MATERIEL.md](docs/MATERIEL.md)). Un appareil à la fois, à basse vitesse
(1,5 Mbit/s), sans concentrateur. Le sixième voyant s'allume quand il est reconnu.

| Touche (AZERTY) | Effet |
|---|---|
| lettres, chiffres, signes, flèches, Shift, Ctrl, Verr. Maj. | comme dans Phosquale, à la gravure ; `<` donne le point |
| pavé numérique 8, 2, 4, 6 et 0 | manette 1 et tir |
| F1 ; flèches, Entrée, Échap | menu |
| F5 | relance la machine |

Le Squale démarre verrouillé en majuscules : appuyer une fois sur Shift avant de taper des chiffres. Une manette USB sert de manette 1.

### Depuis le PC

```sh
python3 tools/squale.py cartouche ../Phosquale/cartouches/invasion.rom    # environ 6 s pour 64 Kio
python3 tools/squale.py clavier            # flèches et Tab : manette 1 ; F1 : menu ; Ctrl-] quitte
python3 tools/squale.py texte 'MF100'
python3 tools/squale.py retirer            # relance sans cartouche
```

Port par défaut `/dev/ttyUSB1`, sinon `--port` avant l'action. Il faut pyserial. La cartouche est perdue à l'extinction.
Un terminal ne signale pas le relâchement des touches : les flèches sont tenues 0,6 s, ce qui est peu commode pour jouer.

### Cassettes

```sh
python3 tools/squale.py cassette ../Phosquale/cassettes/invasion.wav --rapide    # puis E dans le moniteur : charge et lance ; C charge seulement
python3 tools/squale.py rembobiner                                              # ou F7 dans « clavier »
python3 tools/squale.py clavier --enregistre sauvegarde.wav                     # puis S, trois adresses, pour enregistrer
```

Sans `--rapide`, la bande va à la vitesse d'époque : plus de quatre minutes pour Invasion. La lecture part quand le Squale écoute. `make build/bande` est nécessaire.
Relancer la machine rembobine ; éteindre la carte efface la bande.

### Disquettes

```sh
python3 tools/squale.py disquette ../Phosquale/disquettes/invasion.imd --demarre
python3 tools/squale.py disquette autre.imd --lecteur 1       # second lecteur ; --protege : en lecture seule
python3 tools/squale.py sauver copie.imd --lecteur 1          # garde ce que le Squale a écrit
python3 tools/squale.py ejecter --lecteur 1
```

**Ce que le Squale écrit reste dans la carte : sans `sauver`, l'éteindre l'efface.** Le fichier d'origine ne change jamais, sauf `sauver` dessus avec `--remplace`.
`make build/disquette` est nécessaire. FLEX, Forth-83 et SQDOS fonctionnent ; dans SQDOS, attendre l'invite avant de taper.

### Modem

```sh
python3 tools/squale.py cartouche ../Phosquale/cartouches/terminal.rom
python3 tools/squale.py clavier --modem HOTE:PORT
```

L'appel part quand un programme du Squale prend la ligne : 1 200 bauds en réception, 75 en émission. **Rien n'est chiffré** : ne pas y taper de mot de passe.

Voyants : battement, machine en marche, cartouche, réception série, cassette, clavier ou manette USB.

## Essais

```sh
make tests                                       # Verilator ; quelques minutes
make demos DEMOS="demo.rom" FRAMES=600 KEYS=1    # écart avec Phosquale sur un programme animé, image dans build/
```

Résultats et limites : [docs/ESSAIS.md](docs/ESSAIS.md). Matériel : [docs/MATERIEL.md](docs/MATERIEL.md). Suite : [docs/AGILE_PLAN.md](docs/AGILE_PLAN.md).

Licence : EUPL-1.2, sauf `third_party/usb_hid_host` (nand2mario, Apache 2.0).
