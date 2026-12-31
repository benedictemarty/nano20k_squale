#!/usr/bin/env python3
# SPDX-License-Identifier: EUPL-1.2
"""Clavier, cartouches et manette du Squale par le port USB du Tang Nano 20K.

  squale.py cartouche FICHIER   charge une cartouche (1 octet à 64 Kio) et relance la machine
  squale.py retirer             retire la cartouche et relance
  squale.py relance             relance
  squale.py texte "MF100"       tape un texte ; \r pour la touche Ret
  squale.py clavier             clavier et manette 1 (flèches, Tab pour le tir) ; F1 menu, F2 fichiers du PC, F7 rembobine ; Ctrl-] pour quitter
      --dossier DOSSIER         où F2 cherche les fichiers (par défaut, Phosquale, SqPoker, sqminitel, sqbagman et TheHead à côté de ce projet) ; peut être répété
      --modem HOTE:PORT         appelle cette adresse quand un programme du Squale prend la ligne ; rien n'est chiffré. F2 puis M : la choisir ou la changer
      --imprimante FICHIER      ce que le Squale imprime : texte, ajouté au fichier, ou pages d'une Epson si le nom finit par .png
                                (par défaut, squale-imprimante-DATE.txt, créé au premier caractère)
      --enregistre SORTIE.wav   garde ce que le Squale écrit sur cassette
  squale.py cassette BANDE.wav  donne une cassette ; taper ensuite C ou E dans le moniteur. --rapide : 16 fois plus vite
  squale.py rembobiner
  squale.py disquette IMAGE     met une disquette .imd ou .dsk. --lecteur 1 : le second ; --protege ; --demarre : relance dessus
  squale.py sauver IMAGE        copie la disquette de la carte, avec ce que le Squale y a écrit ; --remplace si le fichier existe
  squale.py ejecter             retire la disquette. --jette : même si ses changements n'ont pas été sauvés
"""
import argparse
import array
import math
import os
import select
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import wave

DROITE, GAUCHE, BAS, HAUT, TIR = 1, 2, 4, 8, 0x80
F1 = (b"\x1bOP", b"\x1b[11~", b"\x1b[[A")
F2 = (b"\x1bOQ", b"\x1b[12~", b"\x1b[[B")
MENU = b"\x01M"
F7 = b"\x1b[18~"
ICI = os.path.dirname(os.path.abspath(__file__))
DISQUETTE = os.path.join(ICI, "..", "build", "disquette")
CASE, CASES, PLACE = 6144, 168, 264       # voir rtl/wd1770.v
IMPRIMANTE = os.path.join(ICI, "..", "build", "imprimante")
BANDE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "bande")
DOSSIERS = [os.path.join(ICI, "..", "..", d) for d in ("Phosquale", "SqPoker", "sqminitel/build/sqminitel.rom", "sqminitel/build/sqminitel.wav",
                                                        "sqbagman/build/sqbagman.wav", "sqbagman/build/sqbagman.imd", "TheHead/build/hivernage-fr-squale.imd")]
SERVEURS = [("MiniPavi", "go.minipavi.fr:516"), ("PAVI 3617", "pavi.3617.fr:3617")]
GENRES = {".rom": "Cartouches", ".bin": "Cartouches", ".wav": "Cassettes", ".imd": "Disquettes", ".dsk": "Disquettes"}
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


def outil_disquette(action, source, but):
    if not os.path.exists(DISQUETTE):
        raise ValueError("outil absent : lancer make build/disquette")
    r = subprocess.run([DISQUETTE, action, source, but], capture_output=True, text=True)
    if r.returncode:
        raise ValueError(r.stderr.strip())
    return r.stdout.strip()


def lire_disquette(chemin):
    """Image vers cases, par build/disquette."""
    with tempfile.TemporaryDirectory() as d:
        cases = os.path.join(d, "cases")
        print("Disquette : " + outil_disquette("lire", chemin, cases))
        with open(cases, "rb") as f:
            return f.read()


def utile(case):
    """Nombre d'octets à transmettre : jusqu'à la fin du dernier secteur."""
    fin = 2
    for i in range(min(case[0], 32)):
        p = 8 * (i + 1)
        fin = max(fin, (case[p + 4] | case[p + 5] << 8) + (128 << (case[p + 3] & 3)))
    return min(fin, CASE)


def trame_ecrit(place, octets):
    return b"\x01F" + place.to_bytes(3, "little") + len(octets).to_bytes(2, "little") + octets


class Carte:
    """Mémoire des disquettes de la carte, à 1 000 000 bauds."""

    def __init__(self, port):
        self.port = port
        port.timeout = 1
        port.reset_input_buffer()
        port.write(b"\x01I")
        self.modifiees, self.presentes = 0, 0
        etat = self.attend("M")
        self.modifiees, self.presentes = etat & 3, etat >> 2 & 3

    def attend(self, lettre):
        """Valeur du prochain message de ce genre ; les autres sont passés."""
        for _ in range(64):
            m = self.port.read(3)
            if len(m) < 3 or m[0] != 1:
                break
            if m[1] == ord(lettre):
                return m[2]
        raise ValueError("la carte ne répond pas comme prévu ; il faut la version 0.6.0")

    def vitesse(self, rapide):
        self.port.write(bytes([1, ord("U"), rapide]))
        self.port.flush()
        time.sleep(0.03)
        self.port.baudrate = 1000000 if rapide else 115200
        time.sleep(0.03)

    def __enter__(self):
        self.vitesse(True)
        return self

    def __exit__(self, *_):
        self.vitesse(False)

    def lit(self, place, nombre):
        self.port.write(b"\x01G" + place.to_bytes(3, "little") + nombre.to_bytes(2, "little"))
        self.attend("G")
        octets = self.port.read(nombre)
        if len(octets) != nombre:
            raise ValueError("lecture de la carte interrompue")
        return octets

    def insere(self, lecteur, protege):
        self.port.write(bytes([1, ord("N"), lecteur | 2 | protege << 2]))

    def retire(self, lecteur):
        self.port.write(bytes([1, ord("N"), lecteur]))

    def envoie(self, lecteur, cases):
        """Écrit puis relit chaque case."""
        for i in range(CASES):
            case, place = cases[i * CASE:(i + 1) * CASE], lecteur << 20 | i * CASE
            n = utile(case)
            for _ in range(3):
                self.port.write(trame_ecrit(place, case[:n]))
                if self.lit(place, n) == case[:n]:
                    break
            else:
                raise ValueError("la carte relit autre chose que ce qui a été envoyé")

    def recopie(self, lecteur):
        cases = bytearray()
        for i in range(CASES):
            place = lecteur << 20 | i * CASE
            case = self.lit(place, 2)
            if case[1] & 0x80:
                case = self.lit(place, PLACE)
                n = utile(case)
                case += self.lit(place + PLACE, n - PLACE) if n > PLACE else b""
            else:
                case = b""
            cases += case.ljust(CASE, b"\0")
        return bytes(cases)


def disquette(port, o, cases):
    c = Carte(port)
    if o.action == "sauver":
        if not c.presentes >> o.lecteur & 1:
            raise ValueError("pas de disquette dans le lecteur %d" % o.lecteur)
        port.write(bytes([1, ord("Z"), o.lecteur]))       # avant la copie : ce que le Squale écrirait pendant sera annoncé
        try:
            with c:
                cases = c.recopie(o.lecteur)
            with tempfile.TemporaryDirectory() as d:
                brut = os.path.join(d, "cases")
                with open(brut, "wb") as f:
                    f.write(cases)
                outil_disquette("ecrire", brut, o.valeur)
        except BaseException:
            if c.modifiees >> o.lecteur & 1:
                port.write(bytes([1, ord("Z"), o.lecteur | 2]))
            raise
        print("%s : disquette enregistrée" % o.valeur)
        return
    if c.modifiees >> o.lecteur & 1 and not o.jette:
        raise ValueError("le Squale a écrit sur la disquette du lecteur %d : la sauver d'abord, ou --jette" % o.lecteur)
    c.retire(o.lecteur)
    if o.action == "disquette":
        with c:
            c.envoie(o.lecteur, cases)
        c.insere(o.lecteur, o.protege)
        if o.demarre:
            port.write(b"\x01R")
    port.flush()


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
        elif lettre == "R" and not valeur:
            return self.ferme(maintenant)
        return None

    def ferme(self, maintenant):
        """Écrit le fichier. Appelé aussi en quittant : SQLBasic laisse la ligne ouverte après CSAVE."""
        if not self.ouvert:
            return None
        self.porteuse(maintenant)
        self.ouvert = False
        self.son.extend([0] * self.TAUX)
        with wave.open(self.chemin, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(self.TAUX)
            w.writeframes(self.son.tobytes())
        return "%s : %d octets enregistrés" % (self.chemin, self.octets)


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
            if valeur and not self.cible:
                return "Modem : pas de serveur choisi ; raccrocher, puis F2 et M"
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


class Imprimante:
    """Papier : un fichier de texte, ou des pages d'Epson dessinées par build/imprimante. Rien n'est créé avant le premier octet."""

    def __init__(self, chemin=None):
        self.chemin, self.sortie, self.avant, self.cassee, self.outil = chemin, None, 0, False, None

    def _ouvre(self):
        if not self.chemin:
            self.chemin = time.strftime("squale-imprimante-%Y%m%d-%H%M%S.txt")
        if self.chemin.lower().endswith(".png"):
            if not os.path.exists(IMPRIMANTE):
                raise OSError("build/imprimante manque : make build/imprimante")
            self.outil = subprocess.Popen([IMPRIMANTE, self.chemin], stdin=subprocess.PIPE, bufsize=0, start_new_session=True)
            self.sortie = self.outil.stdin
            return "Imprimante : pages %s-001.png et suivantes, une seconde après l'arrêt" % self.chemin[:-4]
        self.sortie = open(self.chemin, "ab", buffering=0)
        return "Imprimante : " + os.path.abspath(self.chemin)

    def message(self, lettre, valeur, maintenant):
        if lettre != "O" or self.cassee:
            return None
        dit = None
        try:
            if not self.sortie:
                dit = self._ouvre()
            if self.outil:
                self.sortie.write(bytes([valeur]))
            elif valeur and not (valeur == 10 and self.avant == 13):         # RC, ou RC et LF : fin de ligne
                self.sortie.write(b"\n" if valeur == 13 else bytes([valeur]))
            self.avant = valeur or self.avant
        except OSError as e:
            self.cassee = True
            dit = "Imprimante : écriture impossible, la suite est perdue (%s)" % e
        return dit

    def ferme(self):
        if self.sortie:
            try:
                self.sortie.close()
            except OSError:
                pass
        if self.outil:
            self.outil.wait(10)


class Disquettes:
    """Retient ce que la carte dit des disquettes, pour le rappeler en quittant."""

    def __init__(self):
        self.etat = 0

    def message(self, lettre, valeur, maintenant):
        if lettre == "M":
            self.etat = valeur
        return None

    def rappel(self):
        return ["Lecteur %d : disquette modifiée, à garder par « squale.py sauver IMAGE --lecteur %d »" % (i, i) for i in (0, 1) if self.etat >> i & 1]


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


def genre(chemin):
    """Cartouches, Cassettes, Disquettes, ou None : autre chose, moniteur ou jeu de caractères."""
    nom, fin = os.path.splitext(os.path.basename(chemin).lower())
    sorte = GENRES.get(fin)
    if sorte == "Cartouches" and (nom.startswith(("sqmon", "sqlmon", "moniteur", "charset")) or not 1 <= os.path.getsize(chemin) <= 65536):
        return None
    return sorte


def trouve(dossiers):
    """Fichiers à proposer, (genre, chemin) : ceux de chaque dossier et de ses sous-dossiers habituels, ou fichiers donnés."""
    vus = {}
    for d in dossiers:
        if os.path.isfile(d) and genre(d):
            vus.setdefault(os.path.realpath(d), (genre(d), d))
        for sous in ("", "cartouches", "cassettes", "disquettes", "roms", os.path.join("build", "exemples")):
            ici = os.path.join(d, sous) if sous else d
            for nom in sorted(os.listdir(ici), key=str.lower) if os.path.isdir(ici) else ():
                chemin = os.path.join(ici, nom)
                if os.path.isfile(chemin) and genre(chemin):
                    vus.setdefault(os.path.realpath(chemin), (genre(chemin), chemin))
    ordre = list(dict.fromkeys(GENRES.values()))
    return sorted(vus.values(), key=lambda f: ordre.index(f[0]))


def option(action, valeur=None, lecteur=0, jette=False):
    return argparse.Namespace(action=action, valeur=valeur, lecteur=lecteur, protege=False, demarre=False, jette=jette)


def sauve(port, lecteur):
    chemin = os.path.abspath(time.strftime("squale-%Y%m%d-%H%M%S.imd"))
    if os.path.exists(chemin):
        raise ValueError(chemin + " existe déjà")
    disquette(port, option("sauver", chemin, lecteur), b"")


def met_disquette(port, chemin, demande):
    cases = lire_disquette(chemin)
    r = demande("Entrée : dans le lecteur 1, et démarrer dessus ; 1 ou 2 : dans ce lecteur, sans relancer ; autre : annuler > ").strip()
    if r not in ("", "1", "2"):
        return "Annulé"
    lecteur, jette = int(r == "2"), False
    if Carte(port).modifiees >> lecteur & 1:
        s = demande("Le Squale a écrit sur la disquette en place. S : la sauver d'abord ; J : perdre ses changements ; autre : annuler > ").strip().lower()
        if s == "s":
            sauve(port, lecteur)
        elif s != "j":
            return "Annulé"
        jette = s == "j"
    print("Envoi, une dizaine de secondes...", flush=True)
    disquette(port, option("disquette", lecteur=lecteur, jette=jette), cases)
    if r == "":
        port.write(b"\x01E")                     # sans cartouche, sinon c'est elle qui démarre
    return "Disquette %d : %s" % (lecteur + 1, os.path.basename(chemin))


def met_cassette(port, chemin, demande):
    trame = trame_bande(lire_wav(chemin))
    r = demande("Entrée : relancer et charger le programme ; M : seulement mettre la bande ; autre : annuler > ").strip().lower()
    if r not in ("", "m"):
        return "Annulé"
    port.write(b"\x01S\x01" + trame)
    port.flush()
    if r == "":
        port.write(b"\x01E")
        port.flush()
        time.sleep(3)                           # le temps que le moniteur soit prêt
        port.write(b"e")
        return "Cassette : %s, chargement" % os.path.basename(chemin)
    return "Cassette : %s ; E dans le moniteur la charge" % os.path.basename(chemin)


def choisit_serveur(modem, demande):
    print("\nServeur appelé par le modem : " + ("%s:%d" % modem.cible if modem.cible else "aucun"))
    for i, (nom, ou) in enumerate(SERVEURS, 1):
        print("  %2d  %s (%s)" % (i, nom, ou))
    print("Rien n'est chiffré : ne pas y taper de mot de passe.")
    r = demande("Numéro, ou HOTE:PORT ; Entrée seule : ne rien changer > ").strip()
    if r:
        modem.cible = adresse(SERVEURS[int(r) - 1][1] if r.isdigit() and 1 <= int(r) <= len(SERVEURS) else r)
    return "Modem : %s:%d" % modem.cible if modem.cible else "Modem : pas de serveur"


def choisit(port, dossiers, demande=input, modem=None):
    """Liste des fichiers du PC ; envoie celui qui est choisi. Rend ce qui a été fait."""
    liste, avant = trouve(dossiers), None
    for i, (sorte, chemin) in enumerate(liste, 1):
        if sorte != avant:
            print("\n%s" % sorte)
            avant = sorte
        print("  %2d  %s" % (i, os.path.basename(chemin)))
    if not liste:
        print("\nAucun fichier dans " + ", ".join(os.path.normpath(d) for d in dossiers))
    print("\n   R  retirer la cartouche     S1, S2  sauver la disquette 1 ou 2" + ("     M  serveur du modem" if modem else ""))
    try:
        r = demande("Numéro, ou chemin d'un fichier ; Entrée seule : annuler > ").strip()
        if not r:
            return "Annulé"
        if r.lower() == "r":
            port.write(b"\x01E")
            return "Cartouche retirée"
        if r.lower() == "m" and modem:
            return choisit_serveur(modem, demande)
        if r.lower() in ("s1", "s2"):
            sauve(port, int(r[1]) - 1)
            return ""
        if r.isdigit():
            if not 1 <= int(r) <= len(liste):
                return "Pas de numéro " + r
            sorte, chemin = liste[int(r) - 1]
        else:
            chemin = os.path.expanduser(r.strip("'\""))
            if not os.path.isfile(chemin):
                return chemin + " : fichier absent"
            sorte = genre(chemin)
        if modem and not modem.cible and os.path.basename(chemin).lower().startswith("sqminitel"):
            print(choisit_serveur(modem, demande))
        if sorte == "Disquettes":
            return met_disquette(port, chemin, demande)
        if sorte == "Cassettes":
            return met_cassette(port, chemin, demande)
        if sorte == "Cartouches":
            with open(chemin, "rb") as f:
                port.write(trame_cartouche(f.read()))
            port.flush()
            return "Cartouche : " + os.path.basename(chemin)
        return chemin + " : ni cartouche (.rom, .bin), ni cassette (.wav), ni disquette (.imd, .dsk)"
    except (KeyboardInterrupt, EOFError):
        return "\nAnnulé"
    except (OSError, ValueError) as e:
        return "Échec : %s" % e


def clavier(port, appareils=(), dossiers=DOSSIERS):
    import termios
    import tty
    fd = sys.stdin.fileno()
    avant = termios.tcgetattr(fd)
    print("Ctrl-] pour quitter ; flèches et Tab : manette 1 ; F1 : menu, Ret choisit, Échap ferme ; F2 : fichiers du PC", flush=True)
    bits, fin, tampon = 0, 0.0, bytearray()

    def ecoute(port, delai):
        """Transmet les messages de la carte ; rend ce qu'il faut afficher."""
        nonlocal tampon
        dits, limite = [], time.monotonic() + delai
        while True:
            pret = select.select([port.fileno()], [], [], max(0, limite - time.monotonic()))[0]
            if pret:
                tampon += port.read(port.in_waiting or 1)
                dits += [a.message(k, v, time.monotonic()) for k, v in separe(tampon) for a in appareils]
            if not pret or time.monotonic() > limite:
                return [d for d in dits if d]

    def coupe(numero, cadre):
        raise SystemExit(1)                      # fenêtre fermée : l'imprimante est débranchée proprement
    for s in (signal.SIGHUP, signal.SIGTERM):
        signal.signal(s, coupe)
    port.reset_input_buffer()
    port.write(b"\x01I\x01O")                    # état de la ligne et de la cassette ; imprimante branchée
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
                frappe = os.read(fd, 64)
                f2 = next((s for s in F2 if s in frappe), None)
                if f2:
                    if any(getattr(a, "prise", None) or getattr(a, "ouvert", False) for a in appareils):
                        print("Fichiers : attendre la fin de l'appel ou de l'enregistrement\r", flush=True)
                        continue
                    port.write(trame_manettes(0) + b"\x01Q")       # le Squale garde le caractère suivant
                    bits = 0
                    for d in ecoute(port, 0.05):
                        print(d + "\r", flush=True)
                    termios.tcsetattr(fd, termios.TCSAFLUSH, avant)
                    try:
                        print(choisit(port, dossiers, modem=next((a for a in appareils if isinstance(a, Modem)), None)), flush=True)
                    finally:
                        tty.setraw(fd)
                    tampon.clear()
                    port.reset_input_buffer()
                    port.write(b"\x01I\x01O")
                    continue
                texte, neufs, quitter = lire_frappe(frappe)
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
        port.write(trame_manettes(0) + b"\x01P\x00\x01Q")
        dits = ecoute(port, 0.05)
        for a in appareils:
            if isinstance(a, Imprimante):
                a.ferme()
            if isinstance(a, Enregistreur):
                dits.append(a.ferme(time.monotonic()))
        termios.tcsetattr(fd, termios.TCSADRAIN, avant)
        print("\n" + "".join(d + "\n" for d in dits if d), end="")


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--port", default="/dev/ttyUSB1", help="port série de la carte (par défaut %(default)s)")
    a.add_argument("action", choices=["cartouche", "retirer", "relance", "texte", "clavier", "cassette", "rembobiner", "disquette", "sauver", "ejecter"])
    a.add_argument("--lecteur", type=int, choices=[0, 1], default=0)
    for nom in ("--protege", "--demarre", "--remplace", "--jette"):
        a.add_argument(nom, action="store_true")
    a.add_argument("--rapide", action="store_true")
    a.add_argument("--dossier", action="append", metavar="DOSSIER")
    a.add_argument("--modem", metavar="HOTE:PORT")
    a.add_argument("--imprimante", metavar="FICHIER")
    a.add_argument("--enregistre", metavar="SORTIE.wav")
    a.add_argument("valeur", nargs="?")
    o = a.parse_args()
    if o.action in ("cartouche", "texte", "cassette", "disquette", "sauver") and o.valeur is None:
        a.error(o.action + " : il manque le fichier ou le texte")
    try:
        if o.action == "cartouche":
            with open(o.valeur, "rb") as f:
                trame = trame_cartouche(f.read())
        elif o.action == "cassette":
            trame = bytes([1, ord("S"), o.rapide]) + trame_bande(lire_wav(o.valeur))
        elif o.action in ("disquette", "ejecter", "sauver"):
            if o.action == "sauver" and os.path.exists(o.valeur) and not o.remplace:
                raise ValueError(o.valeur + " existe déjà ; --remplace pour l'écraser")
            trame = lire_disquette(o.valeur) if o.action == "disquette" else b""
        else:
            trame = {"retirer": b"\x01E", "relance": b"\x01R", "rembobiner": b"\x01V"}.get(o.action) or trame_texte(o.valeur or "")
        cible = adresse(o.modem) if o.modem else None
    except (OSError, ValueError) as e:
        sys.exit("squale.py : %s" % e)
    import serial
    try:
        with serial.Serial(o.port, 115200) as port:
            if o.action == "clavier":
                suivi = Disquettes()
                clavier(port, [suivi, Modem(cible, port.write), Imprimante(o.imprimante)] + ([Enregistreur(o.enregistre)] if o.enregistre else []), o.dossier or DOSSIERS)
                for ligne in suivi.rappel():
                    print(ligne)
            elif o.action in ("disquette", "ejecter", "sauver"):
                disquette(port, o, trame)
            elif o.action == "texte":
                for c in trame:                     # la carte tape 6 caractères par seconde et en retient 63
                    port.write(bytes([c]))
                    time.sleep(0.17)
            else:
                port.write(trame)
                port.flush()
    except (serial.SerialException, OSError, ValueError) as e:
        sys.exit("squale.py : %s" % e)


if __name__ == "__main__":
    main()
