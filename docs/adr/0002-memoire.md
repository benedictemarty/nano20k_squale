# ADR 0002 : mémoire vive et cartouche en SDRAM

Accepté, 2026-12-29.

- 60 Kio de mémoire vive, 32 Kio d'image et 8 Kio de moniteur dépassent les 46 blocs du GW2AR-18.
- L'image reste dans les blocs : deux accès simultanés, tracé et affichage. Le reste va dans la SDRAM du boîtier.
- Un cycle du 6809 dure 30 ou 31 périodes : trois créneaux fixes (processeur, cartouche, rafraîchissement), sans attente ni arbitre.
- L'horloge de la puce est inversée : une demi-période, 18 ns, de marge dans les deux sens.
