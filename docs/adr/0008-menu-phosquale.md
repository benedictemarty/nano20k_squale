# ADR 0008 : présentation du menu

Accepté, 2026-12-29.

- Le menu reprend l'écran F1 de Phosquale : 80 x 30 caractères de 8 x 16 points, bandeau bleu, cadres cyan sur bleu nuit, ligne choisie en cyan.
  Il occupe tout l'écran au lieu d'un pavé posé sur l'image. La machine continue de tourner derrière.
- Même organisation : un écran principal (moniteur, cartouche, cassette, disquettes, volume, modem), puis la liste des cartouches.
  Ce qui dépend du PC (cassette, disquettes, appel du modem) est montré, pas commandé. Le reste de Phosquale n'a pas d'équivalent sur la carte.
- Les deux moniteurs, SQMON V2R1 et SQLMON, sont dans le FPGA. Contrepartie : la mémoire interne est pleine (46 blocs sur 46).
  Une fonction de plus qui en demande devra en libérer, par exemple en recevant le second moniteur du PC ou de la carte micro-SD.
- Les réglages ne sont pas gardés à l'extinction : volume entier et moniteur par défaut au démarrage.
- La police est lue dans Phosquale (`include/font.h`) à la construction, comme le moniteur : elle n'est pas recopiée ici.
- Les textes sont préparés par `tests/menu_hex.c`, en morceaux de 40 colonnes que `rtl/menu.v` choisit selon l'état de la machine.
