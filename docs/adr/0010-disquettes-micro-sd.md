# ADR 0010 : disquettes sur micro-SD

Accepté, 2026-12-31. Lecture depuis la carte SD et noms longs faits et essayés en simulation ; choix de la disquette dans le menu à faire.

- **Fichiers `.imd` lus tels quels**, sans préparation par le PC. Le format se lit d'un bout à l'autre : `rtl/imd.v` range chaque secteur à mesure dans la case de sa piste, au format de `rtl/wd1770.v`, sans garder de piste en mémoire interne.
- **Mêmes refus que Phosquale**, plus celui de `tools/disquette.h` : une piste de plus de 5 880 octets utiles ne tient pas dans sa case. Une piste décrite deux fois est refusée si l'une des deux déborde ; l'outil du PC ne regarde que la seconde.
- **Lecture qui attend** : le décodeur lève `hold` tant qu'il écrit. Un secteur « même octet partout » en fait écrire jusqu'à 1 024 pour un seul lu. Le lecteur SD arrête alors l'horloge de la carte entre deux octets, ce que le mode SPI permet.
- **Vidage d'abord** : les 168 cases du lecteur sont marquées non formatées avant la lecture. Un fichier refusé en cours de route laisse donc le lecteur vide, comme une cartouche abîmée laisse la machine sans cartouche.
- **Piste valable à la fin seulement** : le nombre de secteurs et la marque de piste sont écrits après le dernier secteur.
- **`.dsk` non lus** : ce format ne décrit pas ses pistes. `tools/disquette.c` en fait un `.imd`.
- **Noms longs** : la liste passe de 16 à 32 caractères par fichier. Elle occupait 1 Kio d'un bloc qui en compte 2 : la synthèse confirme qu'il n'en faut pas de plus (46 sur 46 ; logique 87 %, contre 83 %). Au-delà de 32 caractères, le nom est coupé. Sans nom long, ou si ses morceaux manquent ou ne vont pas avec le nom court (numéros, somme de contrôle), le nom court est montré.
  Les lettres hors de Latin-1 deviennent « ? ». La liste contient les noms prêts à afficher ; le menu ne fait plus que les recopier.
- **Une liste à la fois** : à l'ouverture, la carte est relue pour les cartouches ou pour les disquettes, 63 fichiers au plus de chaque sorte.
- **La machine continue** pendant la lecture d'une disquette ; elle ne s'arrête que pour une cartouche.
