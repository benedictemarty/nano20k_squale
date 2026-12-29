# ADR 0006 : cassette et modem

Accepté, 2026-12-29. L'ACIA 6850 sert aux deux.

- **ACIA** écrite ici, au niveau du bit, comparée cycle par cycle à celle de Phosquale.
- **Lecture** : le PC démodule le WAV (`tools/bande.c`, avec le code de Phosquale) et envoie des blocs d'octets et de durées, gardés en SDRAM, banc 2.
  Démoduler dans le FPGA aurait demandé 12 Mo d'envoi pour Invasion au lieu de 29 Ko. En contrepartie, seules les bandes en 8 bits et 2 arrêts à 1 200 bauds passent.
- **Vitesse rapide** : bande et réception de l'ACIA 16 fois plus vite. Option, éteinte par défaut : un programme qui mesure le temps pourrait échouer.
- **Écriture** : la carte envoie au PC les octets confiés à l'ACIA ; `tools/squale.py` en fait un WAV. Rien n'est gardé dans la carte.
- **Modem** : la carte signale la prise de ligne, le PC appelle une adresse TCP. Comme dans Phosquale, aucun appel entrant et rien n'est chiffré.
- La relance rembobine la bande, contrairement à Phosquale.
- La bande partage le créneau SDRAM de la cartouche, qui attend alors un cycle.
