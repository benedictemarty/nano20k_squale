# Matériel

## Mémoire

| Contenu | Taille | Place |
|---|---|---|
| Mémoire d'image, 4 plans, double port | 32 Kio | 32 blocs BSRAM (16 suffiraient ; les outils les doublent) |
| Moniteur, caractères (deux fois), noms du menu | 8 Kio, 2 x 480 octets, 1 Kio | 8 blocs avec le reste |
| Mémoire vive | 60 Kio | SDRAM, banc 0 |
| Cartouche | 64 Kio | SDRAM, banc 1 |

Les 46 blocs du GW2AR-18 ne suffisent pas pour tout : d'où la SDRAM ([ADR 0002](adr/0002-memoire.md)).

## Horloges

- 27 MHz pour toute la machine et les points HDMI ; 135 MHz pour les sorties HDMI. Le 27 MHz est le 135 MHz divisé par 5.
- EF9365 : 7 impulsions pour 108 périodes, soit 1,75 MHz exactement. 6809 : une impulsion sur deux.
- HDMI : 864 x 624 au lieu de 864 x 625, donc 50,08 Hz comme le Squale, sans déchirure. **Hors norme d'une ligne : un écran peut le refuser.**

## Broches

| Signal | Broche | Source |
|---|---|---|
| quartz, S1, série, HDMI, voyants | voir `constraints/nano20k.cst` | portage Tang Nano 20K de ulx3s_oric |
| I2S : BCK, WS, DIN, ampli | 56, 55, 54, 51 | fichier `atarist_tang_nano20k_lcd.cst` de MiSTeryNano |
| S2 ; micro-SD : CS, SCK, MOSI, MISO | 87 ; 81, 83, 82, 84 | fichier `common.cst` de MiSTeryNano |
| SDRAM | noms imposés `O_sdram_*`, `IO_sdram_dq` | base de données d'apicula |

## Commandes série

115 200 bauds, 8N1. Format décrit en tête de `rtl/serial_link.v`.
