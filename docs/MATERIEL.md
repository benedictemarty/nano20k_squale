# Matériel

## Mémoire

| Contenu | Taille | Place |
|---|---|---|
| Mémoire d'image, 4 plans, double port | 32 Kio | 32 blocs BSRAM (16 suffiraient ; les outils les doublent) |
| Deux moniteurs | 2 x 8 Kio | 8 blocs BSRAM |
| Caractères de l'EF9365, police et textes du menu, noms des cartouches, programme de l'hôte USB | moins de 6 Kio | 6 blocs BSRAM |
| Bande de cassette | 2 Mio | SDRAM, banc 2 |
| Disquettes | 2 x 1 Mio | SDRAM, banc 3 |
| Mémoire vive | 60 Kio | SDRAM, banc 0 |
| Cartouche | 64 Kio | SDRAM, banc 1 |

Les 46 blocs du GW2AR-18 sont tous pris et ne suffiraient pas pour le reste : d'où la SDRAM ([ADR 0002](adr/0002-memoire.md)).

## Horloges

- 27 MHz pour toute la machine et les points HDMI ; 135 MHz pour les sorties HDMI. Le 27 MHz est le 135 MHz divisé par 5.
- EF9365 : 7 impulsions pour 108 périodes, soit 1,75 MHz exactement. 6809 : une impulsion sur deux.
- USB : 12 MHz par une seconde PLL (27 x 4 / 9).
- HDMI : 864 x 624 au lieu de 864 x 625, donc 50,08 Hz comme le Squale, sans déchirure. **Hors norme d'une ligne : un écran peut le refuser.**

## Broches

| Signal | Broche | Source |
|---|---|---|
| quartz, S1, série, HDMI, voyants | voir `constraints/nano20k.cst` | portage Tang Nano 20K de ulx3s_oric |
| I2S : BCK, WS, DIN, ampli | 56, 55, 54, 51 | fichier `atarist_tang_nano20k_lcd.cst` de MiSTeryNano |
| S2 ; micro-SD : CS, SCK, MOSI, MISO | 87 ; 81, 83, 82, 84 | fichier `common.cst` de MiSTeryNano |
| USB : D+, D- | 41, 42 | exemple Tang Nano 20K de usb_hid_host |
| SDRAM | noms imposés `O_sdram_*`, `IO_sdram_dq` | base de données d'apicula |

## Prise USB pour le clavier

La prise USB-C de la carte ne sert qu'au PC. Il faut ajouter une prise USB-A femelle :

| Prise USB-A | Carte |
|---|---|
| 1, VBUS | 5V |
| 2, D- | broche 42, et 15 kΩ vers la masse |
| 3, D+ | broche 41, et 15 kΩ vers la masse |
| 4, masse | GND |

Câblage repris de la documentation de usb_hid_host, **non essayé ici**. Vérifier le repérage des broches sur la carte avant de brancher :
un 5 V sur la broche 41 ou 42 abîmerait le FPGA. Les broches 41 et 42 ne sont prises par rien d'autre dans ce projet.
Alimentation : la prise USB-C de la carte, sur un PC ou un chargeur 5 V ; le clavier prend son courant sur la broche 5V. Ne pas alimenter en même temps
par la broche 5V : la protection de la carte n'a pas été vérifiée. Sans PC, écrire d'abord le programme avec `make flash`.
Clavier ou manette à basse vitesse seulement, sans concentrateur. Sous Linux, `lsusb -t` indique `1.5M` pour un appareil qui convient
(ou `dmesg` : « low-speed USB device »).

## Commandes série

115 200 bauds, 8N1 ; 1 000 000 pendant l'envoi des disquettes. Format décrit en tête de `rtl/serial_link.v` ; dans l'autre sens (broche 69), en tête de `rtl/uplink.v`.
