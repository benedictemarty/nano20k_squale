# nano20k_squale

Le Squale d'Apollo 7 (1984) sur carte Sipeed Tang Nano 20K (FPGA Gowin GW2AR-18), avec l'émulateur Phosquale pour référence.

⚠️ Avertissement : ce programme est un programme généré par Claude Code sous la supervision d'un être humain : il a été utilisé pour améliorer, développer, rendre compatible ou traduire ce logiciel.

**Version 0.1.0** : la machine démarre et joue des cartouches **en simulation**, et le fichier pour le FPGA est produit. **Rien n'a encore été essayé sur une vraie carte.**

| Fait | Absent |
|---|---|
| 6809 à 875 kHz, EF9365, 16 couleurs, 60 Kio de mémoire vive | cassette, modem (ACIA 6850) |
| moniteur d'origine ou SQLMON | disquettes (WD1770) |
| cartouches jusqu'à 64 Kio, manettes | clavier branché sur la carte, crayon lumineux, imprimante |
| image HDMI 576p, son sur la prise haut-parleur | son par HDMI, carte SD |

## Construire et charger

Il faut [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) dans `~/oss-cad-suite` (sinon `make OSS=...`), openFPGALoader, et Phosquale dans `../Phosquale`.

```sh
make                      # build/nano20k_squale.fs
make MONITEUR=libre       # avec SQLMON ; « origine » par défaut si roms/sqmon_2r1.bin est dans Phosquale
make prog                 # charge jusqu'à l'extinction ; make flash : écrit pour de bon
```

Le moniteur et les caractères sont inclus dans le fichier `.fs` : ils ne sont pas dans ce dépôt, mais lus dans Phosquale.

## Utiliser

Écran sur la prise HDMI, petit haut-parleur sur le connecteur prévu, câble USB vers le PC. Le bouton S1 relance la machine.

```sh
python3 tools/squale.py cartouche ../Phosquale/cartouches/invasion.rom    # environ 6 s pour 64 Kio
python3 tools/squale.py clavier            # taper au clavier du PC ; flèches et Tab : manette 1 ; Ctrl-] quitte
python3 tools/squale.py texte 'MF100'
python3 tools/squale.py retirer            # relance sans cartouche
```

Port par défaut `/dev/ttyUSB1`, sinon `--port` avant l'action. Il faut pyserial. La cartouche est perdue à l'extinction.
Un terminal ne signale pas le relâchement des touches : les flèches sont tenues 0,6 s, ce qui est peu commode pour jouer.

Voyants : battement, machine en marche, cartouche, réception série, relais de cassette.

## Essais

```sh
make tests                                       # Verilator ; quelques minutes
make demos DEMOS="demo.rom" FRAMES=600 KEYS=1    # écart avec Phosquale sur un programme animé, image dans build/
```

Résultats et limites : [docs/ESSAIS.md](docs/ESSAIS.md). Matériel : [docs/MATERIEL.md](docs/MATERIEL.md). Suite : [docs/AGILE_PLAN.md](docs/AGILE_PLAN.md).

Licence : EUPL-1.2.
