# ADR 0005 : son par HDMI

Accepté, 2026-12-29.

**Choix** : `rtl/hdmi_tx.v`, écrit ici, en remplacement de la sortie DVI. Un paquet de données par ligne, dans le retour de ligne ; son à 48 kHz, 16 bits,
la même valeur à gauche et à droite. La sortie haut-parleur reste active.

**Pourquoi pas l'émetteur de ulx3s_oric** : il est calé sur 640 x 480 à 32 kHz et répète la valeur courante pour les échantillons en attente.
Son format a servi de point de comparaison.

**Conséquences**

- 48 000 échantillons pour 27 millions de périodes : rapport exact (N = 6144, CTS = 27000), donc pas de dérive.
- La description de l'image annonce un mode sans numéro, puisque 864 x 624 n'est pas dans la norme.
- Un écran DVI sans HDMI pourrait mal accepter les paquets : non essayé.
