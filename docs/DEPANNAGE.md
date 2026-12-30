# Dépannage

Rencontré pendant la mise au point, sauf mention « prévu ».

## Le PC ne voit pas la carte

`lsusb | grep 0403` doit montrer « Future Technology Devices » : c'est la puce USB de la carte.

- Rien : câble de charge seule, mauvais contact, prise. Changer de câble d'abord.
- `dmesg` dit « device descriptor read, error -71 » ou « Maybe the USB cable is bad? » : débrancher tous les câbles, HDMI compris, attendre dix secondes, rebrancher.
- « Permission denied » sur `/dev/ttyUSB1` (prévu) : ajouter l'utilisateur au groupe `dialout`, puis rouvrir la session.
- La carte est sur un autre port (prévu) : `python3 tools/squale.py --port /dev/ttyUSB3 relance`. C'est le second des deux ports de la carte.

## L'image est là, mais la carte n'obéit plus au PC

La puce USB de la carte est passée sur sa propre console au lieu de relier le port au Squale. Vu une fois, juste après un `openFPGALoader` ; cause inconnue.
`python3 -m serial.tools.miniterm /dev/ttyUSB1 115200`, puis Entrée : si `TangNano20K />` répond, taper `choose uart` et Entrée, et quitter par Ctrl-].
La suite a été essayée par un script, pas avec miniterm.

## L'écran reste noir

- Le deuxième voyant dit si la machine tourne.
- L'image fait 864 x 624 périodes, une ligne de moins que la norme : un écran peut la refuser. Seul un boîtier de capture MS2109 a été essayé.
- Un écran DVI peut mal accepter le son dans le signal (prévu).

## Rien ne se passe avec une disquette, une cassette ou le modem

- « pas de disquette dans le lecteur 0 » après un branchement : normal, la mémoire de la carte s'efface à l'extinction.
- FLEX reste une vingtaine de secondes sur « SYSTEME 6809 » : attendre.
- Sous SQDOS, des lettres manquent : elles ont été tapées avant l'invite `+++`.
- Cassette : taper `C` ou `E` dans le moniteur après avoir donné la bande. Pour recommencer, rembobiner.
- Modem « en attente » dans le menu : le PC n'a pas appelé. `squale.py clavier --modem HOTE:PORT` doit rester ouvert.

## La construction échoue

- « horloge par des fils ordinaires » : l'outil de placement n'a pas pu mener une horloge par son chemin réservé. Le fichier serait mauvais, il n'est pas produit. Voir [ESSAIS.md](ESSAIS.md), panne de 0.3.0.
- « 8192 octets attendus » : le moniteur donné n'est pas un moniteur de 8 Kio.
- « caractères d'origine absents : ceux de Phosquale les remplacent » : simple information.
- Mémoire interne : les 46 blocs du FPGA sont pris. Un ajout qui en demande un de plus ne se placera pas.

## Revenir au programme précédent

`openFPGALoader -b tangnano20k -f copie.bin`, avec la copie faite avant `make flash`. Cette restauration n'a pas été essayée.
