#!/usr/bin/env python3
# SPDX-License-Identifier: EUPL-1.2
"""Écrit une cartouche de 28 Kio qui contrôle la SDRAM : testram.py SORTIE.rom
À chaque passe elle affiche deux nombres : erreurs de lecture de la cartouche, erreurs de la mémoire vive de $1000 à $9000. 0000 0000 si tout va bien."""
import sys

ORG, SIZE = 0xC100, 0x7000
code, labels, refs = bytearray(), {}, []


def b(*v):
    code.extend(x & 255 for x in v)


def w(op, a):
    b(*op, a >> 8, a)


def L(n):
    labels[n] = len(code)


def br(op, n):
    refs.append((len(code) + 1, n))
    b(op, 0)


def attendu():                                  # B = octet bas de X ^ octet haut
    b(0x1F, 0x10, 0x34, 0x02, 0xE8, 0xE0)       # TFR X,D ; PSHS A ; EORB ,S+


L("passe")
b(0x1A, 0x50)
for op, a in ((0x7F, 0xF049), (0x7F, 0xF048)):
    w([op], a)                                  # CLR
for v, a in ((0x2C, 0xF049), (0x3C, 0xF047), (0x34, 0xF047)):
    b(0x86, v)
    w([0xB7], a)                                # LDA # ; STA
w([0x10, 0x8E], 0)                              # LDY #0
w([0x8E], 0)                                    # LDX #0
L("lit")
attendu()
w([0x8C], 0x100)
br(0x24, "compare")                             # les 256 premiers octets sont ce programme
w([0xB6], 0xF048)
br(0x20, "suite")
L("compare")
w([0xF1], 0xF048)                               # CMPB
br(0x27, "suite")
b(0x31, 0x21)                                   # LEAY 1,Y
L("suite")
b(0x30, 0x01)                                   # LEAX 1,X
w([0x8C], SIZE)
br(0x26, "lit")
w([0x10, 0xBF], 0xC300)                         # STY

w([0xCE], 0)                                    # LDU #0
w([0x8E], 0x1000)
L("ecrit")
attendu()
b(0xE7, 0x80)                                   # STB ,X+
w([0x8C], 0x9000)
br(0x26, "ecrit")
w([0x8E], 0x1000)
L("relit")
attendu()
b(0xE1, 0x80)                                   # CMPB ,X+
br(0x27, "bon")
b(0x33, 0x41)                                   # LEAU 1,U
L("bon")
w([0x8C], 0x9000)
br(0x26, "relit")
w([0xFF], 0xC302)                               # STU

b(0x1C, 0xAF)                                   # ANDCC : interruptions
for a, fin in ((0xC300, 32), (0xC301, 0), (0xC302, 32), (0xC303, 0)):
    w([0xB6], a)
    b(0x44, 0x44, 0x44, 0x44)
    br(0x8D, "chiffre")
    w([0xB6], a)
    br(0x8D, "chiffre")
    if a == 0xC301:
        b(0x86, 32, 0x3F, 1)
b(0x86, 13, 0x3F, 1, 0x86, 10, 0x3F, 1)
w([0x7E], ORG)
L("chiffre")
b(0x84, 15, 0x8B, 0x30, 0x81, 0x3A)
br(0x25, "va")
b(0x8B, 7)
L("va")
b(0x3F, 1, 0x39)                                # SWI 1 : affiche A

for at, n in refs:
    d = labels[n] - at - 1
    assert -128 <= d < 128, n
    code[at] = d & 255
assert len(code) <= 256, len(code)
rom = bytes(code) + bytes(256 - len(code)) + bytes((i ^ i >> 8) & 255 for i in range(256, SIZE))
with open(sys.argv[1], "wb") as f:
    f.write(rom)
print("%s : %d octets de programme" % (sys.argv[1], len(code)))
