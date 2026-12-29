# ADR 0003 : cartouches sur carte SD

Accepté, 2026-12-29.

- Lecteur FAT en Verilog, en lecture seule, plutôt qu'un petit processeur : aucune mémoire de secteur, rien à compiler à part.
  À revoir si les disquettes (E8) demandent l'écriture ou des sous-dossiers.
- Pas de reprise du lecteur de ulx3s_oric : il sait écrire, mais la suite de clusters de la racine et le CRC n'y sont pas suivis.
- Mode SPI à 4,5 MHz : 64 Kio en moins d'une demi-seconde.
- Menu à un seul bouton : la carte s'utilise sans PC.
- Limites voulues : racine seulement, noms courts, 63 fichiers, FAT12 et exFAT non lus.
