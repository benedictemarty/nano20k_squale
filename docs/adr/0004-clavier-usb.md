# ADR 0004 : clavier USB

Accepté, 2026-12-29.

**Choix** : l'hôte `usb_hid_host` de nand2mario (Apache 2.0), sans changement, dans `third_party/`. `rtl/usb_input.v` traduit ses rapports en touches du Squale.

**Pourquoi** : pas de processeur à ajouter, un bloc de mémoire, un exemple existe pour la Tang Nano 20K, et ulx3s_oric déclare cet hôte validé sur une ULX3S.
Un clavier PS/2 aurait été plus simple, mais il est plus rare et ses signaux sont en 5 V.

**Conséquences**

- Basse vitesse seulement (1,5 Mbit/s), sans concentrateur : une partie des claviers ne marchera pas.
- Quatre touches à la fois, plus Shift et Ctrl. L'hôte ne contrôle pas le CRC des rapports.
- Une seconde PLL donne 12 MHz. Les rapports passent à 27 MHz par un signal qui bascule à chaque rapport.
- Il faut ajouter une prise et deux résistances à la carte.
