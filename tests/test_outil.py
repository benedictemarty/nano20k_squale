# SPDX-License-Identifier: EUPL-1.2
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


unittest.main()
