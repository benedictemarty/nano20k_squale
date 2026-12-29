# ADR 0007 : disquettes

Accepté, 2026-12-29.

- **WD1770** écrit ici, comparé cycle par cycle à celui de Phosquale : mêmes temps, mêmes états, mêmes limites (pas de lecture de piste).
- **Images** : le PC convertit `.imd` et `.dsk` avec le code de Phosquale (`tools/disquette.c`) et les envoie. La carte les garde en SDRAM, banc 3 : deux lecteurs
  de 1 Mio, une case de 6 Kio par piste et par face, 5 880 octets utiles. Une piste plus chargée est refusée. Format en tête de `rtl/wd1770.v`.
- **Écritures** : elles restent dans la carte. `squale.py sauver` les copie dans un fichier. Débrancher la carte les perd. L'outil refuse de remplacer une disquette modifiée sans `--jette`.
- **Accès mémoire** par le créneau du rafraîchissement, largement excédentaire ; au moins un rafraîchissement tous les 8 cycles. Le PC passe avant le contrôleur, sinon un octet reçu se perdait.
- **Port série** à 1 000 000 bauds pendant ces envois, retour à 115 200 ensuite ou après un quart de seconde de silence. Chaque case est relue.
- **Formatage** : la piste est écrite à mesure. Interrompu, il la laisse vide ; Phosquale garde l'ancienne.
- La carte contrôleur n'apparaît qu'à la première disquette, comme dans Phosquale.
