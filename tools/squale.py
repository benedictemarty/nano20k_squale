#!/usr/bin/env python3
# SPDX-License-Identifier: EUPL-1.2
"""Clavier, cartouches et manette du Squale par le port USB du Tang Nano 20K.

  squale.py cartouche FICHIER   charge une cartouche (1 octet à 64 Kio) et relance la machine
  squale.py retirer             retire la cartouche et relance
  squale.py relance             relance
  squale.py texte "MF100"       tape un texte ; \r pour la touche Ret
  squale.py clavier             clavier et manette 1 (flèches, Tab pour le tir) ; F1 menu, F7 rembobine ; Ctrl-] pour quitter
      --modem HOTE:PORT         appelle cette adresse quand un programme du Squale prend la ligne ; rien n'est chiffré
      --enregistre SORTIE.wav   garde ce que le Squale écrit sur cassette
  squale.py cassette BANDE.wav  donne une cassette ; taper ensuite C ou E dans le moniteur. --rapide : 16 fois plus vite
  squale.py rembobiner
"""
import argparse
import array
import math
import os
import select
import socket
import subprocess
import sys
import tempfile
import threading
import time
import wave

DROITE, GAUCHE, BAS, HAUT, TIR = 1, 2, 4, 8, 0x80
F1 = (b"\x1bOP", b"\x1b[11~", b"\x1b[[A")
MENU = b"\x01M"
F7 = b"\x1b[18~"
BANDE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "bande")
FLECHES = {b"A": HAUT, b"B": BAS, b"C": DROITE, b"D": GAUCHE}
TENUE = 0.6         # un terminal ne dit pas quand une touche est relâchée


def trame_cartouche(donnees):
    if not 1 <= len(donnees) <= 65536:
        raise ValueError("une cartouche fait de 1 octet à 64 Kio, pas %d octets" % len(donnees))
    return b"\x01C" + (len(donnees) & 0xFFFF).to_bytes(2, "little") + donnees


def trame_bande(blocs):
    if not 1 <= len(blocs) < 1 << 21:
        raise ValueError("bande vide ou trop longue")
    return b"\x01B" + len(blocs).to_bytes(3, "little") + blocs


def lire_wav(chemin):
    """WAV vers blocs, par build/bande."""
    if not os.path.exists(BANDE):
        raise ValueError("outil absent : lancer make build/bande")
    with tempfile.TemporaryDirectory() as d:
        sortie = os.path.join(d, "bande.sqb")
        r = subprocess.run([BANDE, chemin, sortie], capture_output=True, text=True)
        if r.returncode:
            raise ValueError(r.stderr.strip())
        print("Bande : " + r.stdout.strip())
        with open(sortie, "rb") as f:
            return f.read()


def adresse(texte):
    hote, deux, port = texte.rpartition(":")
    hote = hote[1:-1] if hote.startswith("[") and hote.endswith("]") else hote
    if not deux or not hote or not port.isdigit() or not 1 <= int(port) <= 65535:
        raise ValueError("adresse attendue : HOTE:PORT")
    return hote, int(port)


class Enregistreur:
    """Octets écrits par le Squale vers un WAV : 1 300 Hz = 1, 2 100 Hz = 0, 1 200 bauds, 8 bits, 2 arrêts."""
    TAUX, OCTET = 22050, 11 / 1200

    def __init__(self, chemin):
        self.chemin, self.son, self.phase, self.reste = chemin, array.array("h"), 0.0, 0.0
        self.ouvert, self.fin, self.octets = False, 0.0, 0

    def bits(self, valeur, nombre):
        self.reste += nombre * self.TAUX / 1200
        pas = 2 * math.pi * (1300 if valeur else 2100) / self.TAUX
        while self.reste >= 1:
            self.reste -= 1
            self.phase = (self.phase + pas) % (2 * math.pi)
            self.son.append(int(20000 * math.sin(self.phase)))

    def porteuse(self, maintenant):
        trou = maintenant - self.fin
        if trou > 0.04:                         # moins : retard de l'USB
            self.bits(1, trou * 1200)
            self.fin = maintenant

    def message(self, lettre, valeur, maintenant):
        if lettre == "R" and valeur and not self.ouvert:
            self.ouvert, self.fin = True, maintenant
        elif lettre == "W" and self.ouvert:
            self.porteuse(maintenant)
            for b in [0] + [valeur >> i & 1 for i in range(8)] + [1, 1]:
                self.bits(b, 1)
            self.fin += self.OCTET
            self.octets += 1
        elif lettre == "R" and not valeur and self.ouvert:
            self.porteuse(maintenant)
            self.ouvert = False
            self.son.extend([0] * self.TAUX)
            with wave.open(self.chemin, "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(2)
                w.setframerate(self.TAUX)
                w.writeframes(self.son.tobytes())
            return "%s : %d octets enregistrés" % (self.chemin, self.octets)
        return None


class Modem:
    """Ligne téléphonique : une adresse du réseau, appelée quand le Squale prend la ligne. N'accepte jamais d'appel."""
    AVANCE = 32                                 # caractères confiés à la carte sans accusé

    def __init__(self, cible, ecrit):
        self.cible, self.ecrit, self.prise, self.appel = cible, ecrit, None, 0
        self.libre()

    def libre(self):
        if self.prise:
            self.prise.close()
        self.prise, self.attente, self.dehors, self.iac, self.debut, self.vu, self.fini, self.pret = None, bytearray(), 0, 0, 0.0, 0.0, False, None

    def _appelle(self, numero):
        try:
            s = socket.create_connection(self.cible, 15)
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            s.setblocking(False)
        except OSError:
            s = None
        if numero == self.appel:
            self.pret = (s,)
        elif s:
            s.close()

    def message(self, lettre, valeur, maintenant):
        if lettre == "L":
            self.appel += 1
            self.libre()
            if valeur:
                threading.Thread(target=self._appelle, args=(self.appel,), daemon=True).start()
                return "Modem : appel de %s:%d" % self.cible
            return None
        if lettre == "A":
            self.dehors, self.vu = max(0, self.dehors - 1), maintenant
        elif lettre == "T" and self.prise:
            try:
                self.prise.send(bytes([valeur & 0x7F]))
            except BlockingIOError:
                pass
            except OSError:
                self.fini = True
        return None

    def filtre(self, donnees):
        """Écarte la négociation Telnet et la parité."""
        for v in donnees:
            if self.iac == 1:
                self.iac = 0
                continue
            if self.iac == 2:
                self.iac = 1 if 0xFB <= v <= 0xFE else 0
                if v >= 0xF0 and v != 0xFF:
                    continue
            if v == 0xFF:
                self.iac = 2
                continue
            self.attente.append(v & 0x7F)

    def tour(self, maintenant):
        dit = None
        if self.pret:
            self.prise, self.pret = self.pret[0], None
            if not self.prise:
                return "Modem : pas de réponse"
            self.ecrit(b"\x01P\x01")
            self.debut, dit = maintenant + 0.5, "Modem : en ligne"            # porteuse seule d'abord
        if not self.prise:
            return dit
        if not self.fini and len(self.attente) < 1024:
            try:
                recu = self.prise.recv(1024)
                self.filtre(recu)
                self.fini = not recu
            except BlockingIOError:
                pass
            except OSError:
                self.fini = True
        if self.dehors and maintenant - self.vu > 2:                          # accusés perdus
            self.dehors = 0
        while self.attente and self.dehors < self.AVANCE and maintenant >= self.debut:
            self.ecrit(bytes([1, ord("D"), self.attente.pop(0)]))
            self.dehors, self.vu = self.dehors + 1, maintenant
        if self.fini and not self.attente and not self.dehors:
            self.ecrit(b"\x01P\x00")
            self.libre()
            return "Modem : le correspondant a raccroché"
        return dit


def separe(tampon):
    """Messages complets de la carte, retirés du tampon : 01, lettre, valeur."""
    sortie = []
    while tampon:
        if tampon[0] != 1:
            del tampon[0]
        elif len(tampon) < 3:
            break
        else:
            sortie.append((chr(tampon[1]), tampon[2]))
            del tampon[:3]
    return sortie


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
        if octets.startswith(F7, i):
            texte += b"\x01V"
            i += len(F7)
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


def clavier(port, appareils=()):
    import termios
    import tty
    fd = sys.stdin.fileno()
    avant = termios.tcgetattr(fd)
    print("Ctrl-] pour quitter ; flèches et Tab : manette 1 ; F1 : menu, Ret choisit, Échap ferme", flush=True)
    bits, fin, tampon = 0, 0.0, bytearray()
    port.reset_input_buffer()
    port.write(b"\x01I")                         # état de la ligne et de la cassette
    try:
        tty.setraw(fd)
        while True:
            prets = select.select([fd, port.fileno()], [], [], 0.02)[0]
            maintenant = time.monotonic()
            if port.fileno() in prets:
                tampon += port.read(port.in_waiting or 1)
            dits = [a.message(k, v, maintenant) for k, v in separe(tampon) for a in appareils]
            dits += [a.tour(maintenant) for a in appareils if isinstance(a, Modem)]
            for d in dits:
                if d:
                    print(d + "\r", flush=True)
            if fd in prets:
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
        port.write(trame_manettes(0) + b"\x01P\x00")
        termios.tcsetattr(fd, termios.TCSADRAIN, avant)
        print()


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--port", default="/dev/ttyUSB1", help="port série de la carte (par défaut %(default)s)")
    a.add_argument("action", choices=["cartouche", "retirer", "relance", "texte", "clavier", "cassette", "rembobiner"])
    a.add_argument("--rapide", action="store_true")
    a.add_argument("--modem", metavar="HOTE:PORT")
    a.add_argument("--enregistre", metavar="SORTIE.wav")
    a.add_argument("valeur", nargs="?")
    o = a.parse_args()
    if o.action in ("cartouche", "texte", "cassette") and o.valeur is None:
        a.error(o.action + " : il manque le fichier ou le texte")
    try:
        if o.action == "cartouche":
            with open(o.valeur, "rb") as f:
                trame = trame_cartouche(f.read())
        elif o.action == "cassette":
            trame = bytes([1, ord("S"), o.rapide]) + trame_bande(lire_wav(o.valeur))
        else:
            trame = {"retirer": b"\x01E", "relance": b"\x01R", "rembobiner": b"\x01V"}.get(o.action) or trame_texte(o.valeur or "")
        cible = adresse(o.modem) if o.modem else None
    except (OSError, ValueError) as e:
        sys.exit("squale.py : %s" % e)
    import serial
    try:
        with serial.Serial(o.port, 115200) as port:
            if o.action == "clavier":
                clavier(port, ([Modem(cible, port.write)] if cible else []) + ([Enregistreur(o.enregistre)] if o.enregistre else []))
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
