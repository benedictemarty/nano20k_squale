#!/usr/bin/env python3
# SPDX-License-Identifier: EUPL-1.2
"""Clavier, cartouches et manette du Squale par le port USB du Tang Nano 20K.

  squale.py cartouche FICHIER   charge une cartouche (1 octet à 64 Kio) et relance la machine
  squale.py retirer             retire la cartouche et relance
  squale.py relance             relance
  squale.py texte "MF100"       tape un texte ; \r pour la touche Ret
  squale.py clavier             clavier et manette 1 (flèches, Tab pour le tir) ; F1 menu de la carte SD ; Ctrl-] pour quitter
"""
import argparse
import os
import select
import sys
import time

DROITE, GAUCHE, BAS, HAUT, TIR = 1, 2, 4, 8, 0x80
F1 = (b"\x1bOP", b"\x1b[11~", b"\x1b[[A")
MENU = b"\x01M"
FLECHES = {b"A": HAUT, b"B": BAS, b"C": DROITE, b"D": GAUCHE}
TENUE = 0.6         # un terminal ne dit pas quand une touche est relâchée


def trame_cartouche(donnees):
    if not 1 <= len(donnees) <= 65536:
        raise ValueError("une cartouche fait de 1 octet à 64 Kio, pas %d octets" % len(donnees))
    return b"\x01C" + (len(donnees) & 0xFFFF).to_bytes(2, "little") + donnees


def trame_manettes(m1, m2=0):
    return bytes([1, ord("J"), m1 & 0x8F, m2 & 0x8F])


def trame_texte(texte):
    octets = texte.replace("\\r", "\r").replace("\n", "\r").encode("ascii")
    if 1 in octets:
        raise ValueError("le caractère 1 est réservé aux commandes")
    return octets


def lire_frappe(octets):
    """Sépare ce que donne le terminal : (texte à taper, bits de manette, quitter)."""
    texte, bits, i = b"", 0, 0
    while i < len(octets):
        c = octets[i:i + 1]
        if c == b"\x1d":
            return texte, bits, True
        f1 = next((s for s in F1 if octets.startswith(s, i)), None)
        if f1:
            texte += MENU
            i += len(f1)
            continue
        if c == b"\x1b" and octets[i + 1:i + 2] in (b"[", b"O"):
            bits |= FLECHES.get(octets[i + 2:i + 3], 0)
            i += 3
            continue
        if c == b"\t":
            bits |= TIR
        elif c == b"\n":
            texte += b"\r"
        elif c != b"\x01" and c < b"\x80":
            texte += c
        i += 1
    return texte, bits, False


def clavier(port):
    import termios
    import tty
    fd = sys.stdin.fileno()
    avant = termios.tcgetattr(fd)
    print("Ctrl-] pour quitter ; flèches et Tab : manette 1 ; F1 : menu, Ret choisit, Échap ferme", flush=True)
    bits, fin = 0, 0.0
    try:
        tty.setraw(fd)
        while True:
            if select.select([fd], [], [], 0.02)[0]:
                texte, neufs, quitter = lire_frappe(os.read(fd, 64))
                if quitter:
                    break
                if texte:
                    port.write(texte)
                if neufs:
                    # une direction remplace la précédente ; le tir s'y ajoute
                    bits = neufs | (bits & TIR if neufs & 15 else bits & 15)
                    fin = time.monotonic() + TENUE
                    port.write(trame_manettes(bits))
            if bits and time.monotonic() > fin:
                bits = 0
                port.write(trame_manettes(0))
    finally:
        port.write(trame_manettes(0))
        termios.tcsetattr(fd, termios.TCSADRAIN, avant)
        print()


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--port", default="/dev/ttyUSB1", help="port série de la carte (par défaut %(default)s)")
    a.add_argument("action", choices=["cartouche", "retirer", "relance", "texte", "clavier"])
    a.add_argument("valeur", nargs="?")
    o = a.parse_args()
    if o.action in ("cartouche", "texte") and o.valeur is None:
        a.error(o.action + " : il manque le fichier ou le texte")
    try:
        if o.action == "cartouche":
            with open(o.valeur, "rb") as f:
                trame = trame_cartouche(f.read())
        else:
            trame = {"retirer": b"\x01E", "relance": b"\x01R"}.get(o.action) or trame_texte(o.valeur or "")
    except (OSError, ValueError) as e:
        sys.exit("squale.py : %s" % e)
    import serial
    try:
        with serial.Serial(o.port, 115200) as port:
            if o.action == "clavier":
                clavier(port)
            elif o.action == "texte":
                for c in trame:                     # la carte tape 6 caractères par seconde et en retient 63
                    port.write(bytes([c]))
                    time.sleep(0.17)
            else:
                port.write(trame)
                port.flush()
    except serial.SerialException as e:
        sys.exit("squale.py : %s" % e)


if __name__ == "__main__":
    main()
