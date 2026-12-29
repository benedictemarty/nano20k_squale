# SPDX-License-Identifier: EUPL-1.2
import os
import sys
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


unittest.main()
