# ADR 0010 : disquettes sur micro-SD

Accepté, 2026-12-31. Décodeur fait et essayé en simulation ; raccordement à la carte SD et au menu à faire.

- **Fichiers `.imd` lus tels quels**, sans préparation par le PC. Le format se lit d'un bout à l'autre : `rtl/imd.v` range chaque secteur à mesure dans la case de sa piste, au format de `rtl/wd1770.v`, sans garder de piste en mémoire interne.
- **Mêmes refus que Phosquale**, plus celui de `tools/disquette.h` : une piste de plus de 5 880 octets utiles ne tient pas dans sa case. Une piste décrite deux fois est refusée si l'une des deux déborde ; l'outil du PC ne regarde que la seconde.
- **Lecture qui attend** : le décodeur lève `hold` tant qu'il écrit. Un secteur « même octet partout » en fait écrire jusqu'à 1 024 pour un seul lu. Le lecteur SD devra suspendre son horloge, ce que le mode SPI permet.
- **Vidage d'abord** : les 168 cases du lecteur sont marquées non formatées avant la lecture. Un fichier refusé en cours de route laisse donc le lecteur vide, comme une cartouche abîmée laisse la machine sans cartouche.
- **Piste valable à la fin seulement** : le nombre de secteurs et la marque de piste sont écrits après le dernier secteur.
- **`.dsk` non lus** : ce format ne décrit pas ses pistes. `tools/disquette.c` en fait un `.imd`.
- **Noms longs** : la liste passe de 16 à 32 caractères par fichier. Elle occupe 1 Kio d'un bloc qui en compte 2, donc sans bloc de plus en principe ; à vérifier à la synthèse, les 46 blocs étant pris. Au-delà de 32 caractères, le nom est coupé. Sans nom long, ou s'il est abîmé, le nom court est montré.
