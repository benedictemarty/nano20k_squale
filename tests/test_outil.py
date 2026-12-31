# SPDX-License-Identifier: EUPL-1.2
import argparse
import contextlib
import io
import os
import socket
import sys
import tempfile
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "tools"))
sys.dont_write_bytecode = True
import squale


class Trames(unittest.TestCase):
    def test_cartouche(self):
        self.assertEqual(squale.trame_cartouche(b"abc"), b"\x01C\x03\x00abc")
        self.assertEqual(squale.trame_cartouche(bytes(65536))[:4], b"\x01C\x00\x00")
        for mauvais in (b"", bytes(65537)):
            self.assertRaises(ValueError, squale.trame_cartouche, mauvais)

    def test_manettes(self):
        self.assertEqual(squale.trame_manettes(0xFF), b"\x01J\x8f\x00")

    def test_texte(self):
        self.assertEqual(squale.trame_texte("A\\rB\n"), b"A\rB\r")
        self.assertRaises(ValueError, squale.trame_texte, "\x01")
        self.assertRaises(ValueError, squale.trame_texte, "é")

    def test_frappe(self):
        self.assertEqual(squale.lire_frappe(b"m\x1b[A\t"), (b"m", squale.HAUT | squale.TIR, False))
        self.assertEqual(squale.lire_frappe(b"\x1bOD\n"), (b"\r", squale.GAUCHE, False))
        self.assertEqual(squale.lire_frappe(b"\x1b"), (b"\x1b", 0, False))
        self.assertEqual(squale.lire_frappe(b"a\x1db"), (b"a", 0, True))
        self.assertEqual(squale.lire_frappe(b"\x1bOP\r"), (b"\x01M\r", 0, False))
        self.assertEqual(squale.lire_frappe(b"\x1b[11~"), (b"\x01M", 0, False))
        self.assertEqual(squale.lire_frappe(b"\x01\xc3\xa9"), (b"", 0, False))


    def test_bande(self):
        self.assertEqual(squale.trame_bande(b"abc"), b"\x01B\x03\x00\x00abc")
        self.assertRaises(ValueError, squale.trame_bande, b"")
        self.assertEqual(squale.lire_frappe(b"\x1b[18~"), (b"\x01V", 0, False))

    def test_messages(self):
        t = bytearray(b"zz\x01L\x01\x01W\x01\x01T")
        self.assertEqual(squale.separe(t), [("L", 1), ("W", 1)])
        self.assertEqual(t, b"\x01T")

    def test_adresse(self):
        self.assertEqual(squale.adresse("localhost:23"), ("localhost", 23))
        self.assertEqual(squale.adresse("[::1]:65535"), ("::1", 65535))
        for mauvais in ("", "a", "a:", ":5", "a:0", "a:65536", "a:12x"):
            self.assertRaises(ValueError, squale.adresse, mauvais)


class Appareils(unittest.TestCase):
    def test_enregistreur(self):
        """Des octets au WAV, puis relus par l'outil de bande."""
        if not os.path.exists(squale.BANDE):
            self.skipTest("build/bande absent")
        with tempfile.TemporaryDirectory() as d:
            e = squale.Enregistreur(os.path.join(d, "x.wav"))
            octets, t = bytes(range(256)), 100.0
            e.message("R", 1, t)
            t += 3
            for v in octets:
                e.message("W", v, t + (v % 3) * 0.01)
                t += 11 / 1200
            self.assertIn("256 octets", e.message("R", 0, t + 0.5))
            blocs = squale.lire_wav(e.chemin)
        self.assertEqual(blocs[:1], b"\x01")
        self.assertIn(b"\x02\x01\x00" + octets, blocs)

    def test_enregistrement_non_ferme(self):
        """SQLBasic laisse la ligne ouverte après CSAVE : quitter l'outil écrit quand même le fichier."""
        if not os.path.exists(squale.BANDE):
            self.skipTest("build/bande absent")
        with tempfile.TemporaryDirectory() as d:
            e = squale.Enregistreur(os.path.join(d, "x.wav"))
            self.assertIsNone(e.ferme(1.0))
            self.assertFalse(os.path.exists(e.chemin))
            e.message("R", 1, 1.0)
            for i, v in enumerate(b"SQUALE"):
                e.message("W", v, 4.0 + i * 11 / 1200)
            self.assertIn("6 octets", e.ferme(5.0))
            self.assertIn(b"SQUALE", squale.lire_wav(e.chemin))
            self.assertIsNone(e.message("R", 0, 6.0))

    def test_modem(self):
        """Serveur ouvert ici : rien ne sort de l'ordinateur."""
        serveur = socket.create_server(("127.0.0.1", 0))
        ecrits = []
        m = squale.Modem(serveur.getsockname(), ecrits.append)

        def attends(vrai):
            for _ in range(500):
                m.tour(time.monotonic())
                if vrai():
                    return
                time.sleep(0.005)
            self.fail("délai dépassé")
        m.message("L", 1, 0)
        autre, _ = serveur.accept()
        autre.sendall(b"\xff\xfb\x01A\xe1" + b"x" * 60)
        attends(lambda: len(ecrits) == 33)
        self.assertEqual(ecrits[:3], [b"\x01P\x01", b"\x01DA", b"\x01Da"])
        for _ in range(32):
            m.message("A", 0, time.monotonic())
        attends(lambda: len(ecrits) == 63)
        m.message("T", 0xC2, 0)
        self.assertEqual(autre.recv(9), b"B")
        autre.close()
        for _ in range(30):
            m.message("A", 0, time.monotonic())
        attends(lambda: ecrits[-1] == b"\x01P\x00")
        serveur.close()


class FausseCarte:
    """Port série et mémoire des disquettes, comme rtl/serial_link.v et rtl/uplink.v."""

    def __init__(self, faute=0):
        self.m, self.rendu, self.recu = bytearray(b"\xa5" * (1 << 21)), bytearray(), bytearray()
        self.ordres = []
        self.presentes, self.modifiees, self.protegees, self.baudrate, self.rapide, self.faute = 0, 0, 0, 115200, False, faute

    def reset_input_buffer(self):
        self.rendu.clear()

    def flush(self):
        pass

    def read(self, n):
        r = bytes(self.rendu[:n])
        del self.rendu[:n]
        return r

    def write(self, octets):
        assert self.rapide == (self.baudrate == 1000000)
        self.recu += octets
        while len(self.recu) > 1:
            r, c = self.recu, chr(self.recu[1])
            assert r[0] == 1
            if c in "ESC":                          # relance, vitesse de la bande, cartouche : gardées, sans effet ici
                n = {"E": 2, "S": 3}.get(c) or 4 + (int.from_bytes(r[2:4], "little") or 65536)
                if len(r) < n:
                    return
                self.ordres.append(bytes(r[:n]))
                del self.recu[:n]
                continue
            n = {"I": 2, "R": 2, "U": 3, "N": 3, "Z": 3, "F": 7, "G": 7}[c]
            if len(r) < n:
                return
            v = r[2] if n > 2 else 0
            place, taille = int.from_bytes(r[2:5], "little"), int.from_bytes(r[5:7], "little")
            if c == "F":
                n += taille
                if len(r) < n:
                    return
                self.m[place:place + taille] = r[7:n]
                if self.faute:
                    self.faute -= 1
                    self.m[place] ^= 1
            elif c == "G":
                self.rendu += b"\x01G\x00" + self.m[place:place + taille]
            elif c == "I":
                self.rendu += b"\x01L\x00\x01R\x00\x01M" + bytes([self.presentes << 2 | self.modifiees])
            elif c == "U":
                self.rapide = bool(v)
            elif c in "NZ":
                bit = 1 << (v & 1)
                self.modifiees = self.modifiees & ~bit | (bit if c == "Z" and v & 2 else 0)
                if c == "N":
                    self.presentes = self.presentes & ~bit | (bit if v & 2 else 0)
            del self.recu[:n]


def options(action, valeur=None, **plus):
    o = dict(action=action, valeur=valeur, lecteur=0, protege=False, demarre=False, remplace=False, jette=False)
    return argparse.Namespace(**{**o, **plus})


class Disquette(unittest.TestCase):
    def cases(self):
        m = bytearray(squale.CASE * squale.CASES)
        for c in range(3):
            p = 2 * c * squale.CASE
            m[p:p + 2] = bytes([4, 0x81])
            for s in range(4):
                a = squale.PLACE + 256 * s
                m[p + 8 * (s + 1):p + 8 * (s + 1) + 6] = bytes([c, 0, s + 1, 1, a & 255, a >> 8])
                m[p + a:p + a + 256] = bytes((c * 7 + s + i) & 255 for i in range(256))
        return bytes(m)

    def test_utile(self):
        m = self.cases()
        self.assertEqual(squale.utile(m[:squale.CASE]), squale.PLACE + 1024)
        self.assertEqual(squale.utile(bytes(squale.CASE)), 2)
        self.assertEqual(squale.utile(b"\xff" * squale.CASE), squale.CASE)

    def test_aller_retour(self):
        """Une faute de transmission est réparée ; la disquette relue est celle envoyée ; les refus protègent les changements."""
        if not os.path.exists(squale.DISQUETTE):
            self.skipTest("build/disquette absent")
        carte, cases = FausseCarte(faute=2), self.cases()
        for lecteur in (0, 1):
            squale.disquette(carte, options("disquette", lecteur=lecteur), cases)
        self.assertEqual(carte.presentes, 3)
        with tempfile.TemporaryDirectory() as d:
            image = os.path.join(d, "x.imd")
            carte.modifiees = 2
            self.assertRaises(ValueError, squale.disquette, carte, options("disquette", lecteur=1), cases)
            self.assertRaises(ValueError, squale.disquette, carte, options("sauver", os.path.join(d, "absent", "x.imd"), lecteur=1), b"")
            self.assertEqual(carte.modifiees, 2)                # rien n'est perdu : toujours annoncée modifiée
            with contextlib.redirect_stdout(io.StringIO()):
                squale.disquette(carte, options("sauver", image, lecteur=1), b"")
                self.assertEqual(carte.modifiees, 0)
                self.assertEqual(squale.lire_disquette(image), cases)
        squale.disquette(carte, options("ejecter"), b"")
        self.assertEqual(carte.presentes, 2)
        self.assertRaises(ValueError, squale.disquette, carte, options("sauver", "x.imd"), b"")

    def test_carte_muette(self):
        muette = FausseCarte()
        muette.write = lambda octets: None
        self.assertRaises(ValueError, squale.Carte, muette)
        self.assertRaises(ValueError, squale.disquette, FausseCarte(faute=1000), options("disquette"), self.cases())

    def test_rappel(self):
        s = squale.Disquettes()
        s.message("M", 0b1110, 0)
        self.assertEqual(len(s.rappel()), 1)


class Fichiers(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        self.addCleanup(self.d.cleanup)
        for nom, taille in (("cartouches/b.rom", 9), ("cartouches/A.BIN", 7), ("roms/sqmon_2r1.bin", 8192), ("roms/charset_x.rom", 480),
                            ("roms/gros.rom", 65537), ("cartouches/vide.rom", 0), ("disquettes/d.imd", 5), ("cassettes/k.wav", 5), ("cassettes/note.txt", 5)):
            chemin = os.path.join(self.d.name, nom)
            os.makedirs(os.path.dirname(chemin), exist_ok=True)
            with open(chemin, "wb") as f:
                f.write(b"x" * taille)

    def choisit(self, carte, *reponses):
        suite = list(reponses)
        with contextlib.redirect_stdout(io.StringIO()) as s:
            r = squale.choisit(carte, [self.d.name], lambda _: suite.pop(0))
        self.assertEqual(suite, [])
        return r, s.getvalue()

    def test_liste(self):
        noms = [(g, os.path.basename(c)) for g, c in squale.trouve([self.d.name, self.d.name, "/absent"])]
        self.assertEqual(noms, [("Cartouches", "A.BIN"), ("Cartouches", "b.rom"), ("Cassettes", "k.wav"), ("Disquettes", "d.imd")])

    def test_cartouche(self):
        c = FausseCarte()
        self.assertIn("b.rom", self.choisit(c, "2")[0])
        self.assertIn("A.BIN", self.choisit(c, "'%s/cartouches/A.BIN' " % self.d.name)[0])
        self.choisit(c, "R")
        self.assertEqual(c.ordres, [b"\x01C\x09\x00" + b"x" * 9, b"\x01C\x07\x00" + b"x" * 7, b"\x01E"])
        for faux in ("", "0", "5", "absent.rom", self.d.name + "/cassettes/note.txt", self.d.name + "/roms/charset_x.rom"):
            self.choisit(c, faux)
        self.assertEqual(len(c.ordres), 3)
        self.assertIn("Échec", self.choisit(c, "4")[0])          # image illisible : dit, sans rien envoyer
        self.assertEqual(c.presentes, 0)

    def test_serveur(self):
        """SQMINITEL demande le serveur s'il n'y en a pas ; M le change ; une adresse fausse ne change rien."""
        os.rename(self.d.name + "/cartouches/b.rom", self.d.name + "/cartouches/sqminitel.rom")
        c, m = FausseCarte(), squale.Modem(None, None)
        self.assertIn("pas de serveur", m.message("L", 1, 0))

        def tour(*reponses):
            suite = list(reponses)
            with contextlib.redirect_stdout(io.StringIO()):
                r = squale.choisit(c, [self.d.name + "/cartouches/sqminitel.rom"], lambda _: suite.pop(0), m)
            self.assertEqual(suite, [])
            return r
        self.assertIn("sqminitel.rom", tour("1", "1"))
        self.assertEqual((m.cible, len(c.ordres)), (("go.minipavi.fr", 516), 1))
        tour("1")
        self.assertIn("exemple:23", tour("m", "exemple:23"))
        self.assertIn("Échec", tour("M", "9"))
        tour("M", "")
        self.assertEqual(m.cible, ("exemple", 23))

    def test_disquette(self):
        if not os.path.exists(squale.DISQUETTE):
            self.skipTest("build/disquette absent")
        cases = Disquette().cases()
        brut = os.path.join(self.d.name, "brut")
        with open(brut, "wb") as f:
            f.write(cases)
        os.remove(self.d.name + "/disquettes/d.imd")
        squale.outil_disquette("ecrire", brut, self.d.name + "/disquettes/d.imd")
        c = FausseCarte()
        self.assertIn("Disquette 1", self.choisit(c, "4", "")[0])
        self.assertEqual((c.presentes, c.ordres), (1, [b"\x01E"]))
        self.assertIn("Disquette 2", self.choisit(c, "4", "2")[0])
        self.assertEqual((c.presentes, len(c.ordres)), (3, 1))
        self.assertEqual(self.choisit(c, "4", "x")[0], "Annulé")
        c.modifiees = 1
        self.assertEqual(self.choisit(c, "4", "1", "")[0], "Annulé")
        self.assertEqual(c.modifiees, 1)
        ici = os.getcwd()
        os.chdir(self.d.name)
        try:
            self.assertIn("Disquette 1", self.choisit(c, "4", "1", "s")[0])
            self.assertEqual(len([n for n in os.listdir(".") if n.startswith("squale-")]), 1)
        finally:
            os.chdir(ici)
        c.modifiees = 1
        self.assertIn("Disquette 1", self.choisit(c, "4", "1", "J")[0])
        self.assertEqual(c.modifiees, 0)

    def test_imprimante(self):
        """Texte : fins de ligne, ajout, rien sans impression ; pages : un PNG ; fichier impossible : dit une fois."""
        def imprime(chemin, octets):
            p = squale.Imprimante(chemin)
            dits = [p.message("O", v, 0) for v in octets]
            p.message("W", 65, 0)
            p.ferme()
            return [d for d in dits if d]
        txt, png = self.d.name + "/papier.txt", self.d.name + "/page.png"
        self.assertEqual(imprime(txt, b""), [])
        self.assertFalse(os.path.exists(txt))
        self.assertEqual(len(imprime(txt, b"UN\r\n\0DEUX\r")), 1)
        imprime(txt, b"TROIS\n\n")
        with open(txt, "rb") as f:
            self.assertEqual(f.read(), b"UN\nDEUX\nTROIS\n\n")
        self.assertIn("page-001.png", imprime(png, b"BONJOUR\r\n")[0])
        with open(self.d.name + "/page-001.png", "rb") as f:
            self.assertEqual(f.read(4), b"\x89PNG")
        self.assertIn("impossible", "".join(imprime(self.d.name, b"ab")))

    def test_f2(self):
        """Dans un vrai terminal : F2, un numéro, puis de nouveau la frappe."""
        import threading
        maitre, esclave = os.openpty()
        tube, bout = os.pipe()
        self.addCleanup(lambda: [os.close(x) for x in (maitre, tube, bout)])
        c = FausseCarte()
        ecrits = []
        c.fileno, c.in_waiting, c.write = lambda: tube, 0, ecrits.append
        avant, sys.stdin = sys.stdin, os.fdopen(esclave)

        def frappe():
            for t in (b"a", b"\x1bOQ", b"2\n", b"b", b"\x1b[12~", b"\n", b"c", b"\x1d"):
                time.sleep(0.15)
                os.write(maitre, t)
        try:
            with contextlib.redirect_stdout(io.StringIO()) as s:
                f = threading.Thread(target=frappe)
                f.start()
                squale.clavier(c, (), [self.d.name])
                f.join()
        finally:
            sys.stdin.close()
            sys.stdin = avant
        self.assertIn("Cartouche : b.rom", s.getvalue())
        utiles = [e for e in ecrits if e[:2] not in (b"\x01J", b"\x01I")]
        self.assertEqual([e for e in ecrits if e == b"\x01I\x01O"], [b"\x01I\x01O"] * 3)          # rebranchée après chaque F2
        self.assertEqual(utiles, [b"a", b"\x01C\x09\x00" + b"x" * 9, b"b", b"c"])


unittest.main()
