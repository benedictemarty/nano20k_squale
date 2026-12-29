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


unittest.main()
