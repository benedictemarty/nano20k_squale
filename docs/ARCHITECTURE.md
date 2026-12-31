# Architecture

## Vue d'ensemble

```
                    27 MHz pour tout ; une image = 864 x 624 périodes = 312 lignes du Squale
  PC ── série ──► uart_rx ► serial_link ─┬─ touches, manettes ─► squale_board ◄─ bus ─► cpu6809
                                         ├─ cartouche, bande, disquettes ─► sdram32 (8 Mio)
  PC ◄─ série ─── uplink ◄───────────────┴─ état, modem, cassette, imprimante, disquettes relues
  clavier USB ──► usb_hid_host ► usb_input ─► touches, manette, menu
  micro-SD ─────► sd_reader ► sd_cart ─► cartouche en SDRAM, noms pour le menu
  squale_board : ef9365 + squale_video, pia6821 (3), ay8910, acia6850, wd1770, moniteurs
  image ─► video_out (◄ menu) ─► hdmi_tx ► tmds_encoder ─► HDMI
  son ───► volume ► i2s_out ─► haut-parleur, et échantillons vers hdmi_tx
```

`squale_core.v` contient toute la machine sans rien de propre au FPGA : c'est lui que la simulation exécute. `top_nano20k.v` ajoute les horloges, les sorties HDMI et les broches.

## Modules

| Fichier de `rtl/` | Rôle |
|---|---|
| `cpu6809.v` | processeur 6809, un état par cycle de bus |
| `squale_board.v` | carte mère : décodage des adresses, moniteurs, circuits |
| `ef9365.v`, `squale_video.v` | processeur graphique, quatre plans de 256 x 256 |
| `pia6821.v`, `ay8910.v`, `acia6850.v` | clavier et cartouche ; son et manettes ; cassette et modem |
| `wd1770.v` | contrôleur de disquettes et deux lecteurs |
| `imd.v` | décodeur de fichiers `.imd`, derrière `sd_cart.v` ; écrit en SDRAM quand ni le contrôleur de disquettes ni le PC ne la demandent |
| `line.v` | bande et ligne du modem, branchées sur l'ACIA |
| `sdram32.v` | mémoire SDRAM, créneaux fixes |
| `serial_link.v`, `uplink.v`, `uart_rx.v`, `keymap.v` | échanges avec le PC |
| `sd_reader.v`, `sd_cart.v` | carte micro-SD, FAT16 et FAT32 en lecture |
| `usb_input.v`, `usb_hid_host_rom.v` | clavier et manette USB |
| `menu.v` | menu à l'écran |
| `video_out.v`, `hdmi_tx.v`, `tmds_encoder.v` | balayage, HDMI avec son |
| `i2s_out.v` | haut-parleur |

## Adresses vues par le 6809

| Adresses | Contenu |
|---|---|
| `0000`-`EFFF` | mémoire vive, 60 Kio |
| `F000` | EF9365 |
| `F010` | REG1 : couleur, cassette ou modem, prise de ligne, banque du moniteur |
| `F020`, `F030` | points relus |
| `F040` | PIA : cartouche et clavier |
| `F050` | ACIA |
| `F060` | AY-3-8910 |
| `F080`, `F088` | WD1770 et son PIA, présents dès la première disquette |
| `F100`-`FFFF` | moniteur, deux banques |

La cartouche n'est pas dans l'espace du 6809 : elle se lit octet par octet à travers un PIA.

## Temps

- 27 MHz partout. 1,75 MHz par 7 impulsions toutes les 108 périodes ; une sur deux donne le cycle du 6809, soit 30 ou 31 périodes.
- Une image dure exactement 312 lignes de 64 µs. La machine part toujours au même point du balayage : c'est ce qui permet de comparer image par image avec Phosquale.
- SDRAM : trois créneaux par cycle, processeur, puis cartouche ou bande, puis rafraîchissement ou disquettes.

## Outils et essais

- `tools/squale.py` parle à la carte ; `tools/bande.c` et `tools/disquette.c` convertissent WAV, IMD et DSK avec le code de Phosquale.
- `tools/testram.py` fabrique une cartouche qui contrôle la mémoire.
- `tests/tb_*.cpp` : un banc Verilator par circuit, avec le circuit de Phosquale à côté. `tests/tb_core.cpp` : la machine entière, avec des modèles de SDRAM, de carte SD et de clavier USB.
- `tests/charset_hex.c` et `tests/menu_hex.c` préparent les caractères et les textes du menu.

L'imprimante est sur le port B du PIA de la cartouche : octet pris à la descente de CB2, acquitté par CB1 une fois parti vers le PC, 100 µs au plus tôt.
Tant que le PC n'écoute pas, l'octet est gardé et le programme attend. À l'allumage de l'imprimante et à chaque relance, un acquittement seul : SQMON V2R1 l'attend avant son premier caractère.
Cet acquittement à la relance est supposé ; Phosquale ne le fait qu'au branchement.

Le protocole série est décrit en tête de `rtl/serial_link.v` et de `rtl/uplink.v`, le format des disquettes en mémoire en tête de `rtl/wd1770.v`, celui des bandes en tête de `rtl/line.v`.
Les choix et leurs raisons sont dans [adr](adr).
