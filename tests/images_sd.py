# SPDX-License-Identifier: EUPL-1.2
"""Images de cartes SD pour les essais : formatées par mkfs.vfat, remplies ici, contrôlées par fsck.vfat.
Usage : images_sd.py DOSSIER [CARTOUCHE.rom | IMAGE.imd ...]"""
import os
import random
import struct
import subprocess
import sys

OUTILS = dict(os.environ, PATH=os.environ["PATH"] + ":/usr/sbin:/sbin")


class Fat:
    def __init__(self, chemin, taille, bits, spc, debut=0):
        self.chemin, self.debut = chemin, debut * 512
        partition = chemin + ".part"
        with open(partition, "wb") as f:
            f.truncate(taille)
        subprocess.run(["mkfs.vfat", "-F", str(bits), "-s", str(spc), "-S", "512", "-n", "SQUALE", partition], check=True, env=OUTILS, stdout=subprocess.DEVNULL)
        self.f = open(partition, "r+b")
        b = self.f.read(512)
        self.bits, self.spc = bits, spc
        reserve, = struct.unpack_from("<H", b, 14)
        self.nfat = b[16]
        racine, = struct.unpack_from("<H", b, 17)
        self.taille_fat = struct.unpack_from("<H", b, 22)[0] or struct.unpack_from("<I", b, 36)[0]
        self.fat = reserve
        self.racine = reserve + self.nfat * self.taille_fat
        self.donnees = self.racine + racine // 16
        self.dir = [struct.unpack_from("<I", b, 44)[0]] if bits == 32 else None
        self.entrees = [self.lire(self.racine * 512 if bits == 16 else self.place(self.dir[0]), 32)]     # nom du volume
        self.libre = 3
        self.liste = []
        self.disquettes = []

    def lire(self, a, n):
        self.f.seek(a)
        return self.f.read(n)

    def ecrire(self, a, d):
        self.f.seek(a)
        self.f.write(d)

    def place(self, c):
        return (self.donnees + (c - 2) * self.spc) * 512

    def lier(self, c, v):
        n = self.bits // 8
        for i in range(self.nfat):
            self.ecrire((self.fat + i * self.taille_fat) * 512 + c * n, v.to_bytes(n, "little"))

    def chaine(self, n, trou):
        r = []
        for _ in range(n):
            r.append(self.libre)
            self.libre += 1 + (random.randrange(1, 200) if trou else 0)
        fin = 0x0FFFFFFF if self.bits == 32 else 0xFFFF
        for a, b in zip(r, r[1:] + [fin]):
            self.lier(a, b)
        return r

    def fichier(self, nom, donnees, attr=0x20, visible=True, trou=False, coupe=False, long_=None, defaut=None, minuscules=0):
        """long_ : nom long. defaut : ce qui l'abîme, et fait montrer le nom court. minuscules : 8 pour le nom, 16 pour l'extension, comme Windows."""
        n83 = nom.split(".")[0].ljust(8) + (nom.split(".") + [""])[1].ljust(3)
        pas = self.spc * 512
        cl = self.chaine(-(-len(donnees) // pas), trou) if donnees else []
        for i, c in enumerate(cl):
            self.ecrire(self.place(c), donnees[i * pas:(i + 1) * pas])
        if coupe:
            self.lier(cl[len(cl) // 2], 0x0FFFFFFF if self.bits == 32 else 0xFFFF)
        premier = cl[0] if cl else 0
        if long_:
            somme = 0
            for o in n83.encode():
                somme = ((somme >> 1) + ((somme & 1) << 7) + o) & 255
            u = long_.encode("utf-16le")
            u += b"\0\0" if len(u) % 26 else b""
            u += b"\xff" * (-len(u) % 26)
            m = [u[i:i + 26] for i in range(0, len(u), 26)]
            if defaut == "somme":
                somme ^= 1
            for i in range(len(m), 0, -1):
                if defaut == "trou" and i == 1 or defaut == "debut" and i == len(m):
                    continue
                p = m[i - 1]
                self.entrees.append(bytes([i | (0x40 if i == len(m) else 0)]) + p[:10] + bytes([15, 0, somme]) + p[10:22] + b"\0\0" + p[22:])
        self.entrees.append((b"\xe5" + n83.encode()[1:] if defaut == "efface" else n83.encode()) + bytes([attr, minuscules]) + bytes(7) + struct.pack("<H", premier >> 16) + bytes(4) + struct.pack("<HI", premier & 0xFFFF, len(donnees)))
        if visible:
            if long_ and not defaut:                        # Latin-1 gardé, le reste en « ? », 32 lettres
                vu = "".join(c if 32 <= ord(c) < 127 or 160 <= ord(c) < 256 else "?" * (len(c.encode("utf-16le")) // 2) for c in long_)[:32]
            else:
                a, b = n83[:8].rstrip(), n83[8:].rstrip()
                vu = (a.lower() if minuscules & 8 else a) + "." + (b.lower() if minuscules & 16 else b)
            (self.disquettes if n83.endswith("IMD") else self.liste).append((vu, None if coupe else donnees))

    def efface(self, nom):
        self.entrees.append(b"\xe5" + nom.split(".")[0][1:].ljust(7).encode() + b"ROM" + b"\x20" + bytes(14) + struct.pack("<HI", 9, 700))

    def dossier(self, nom):
        c, = self.chaine(1, False)
        self.ecrire(self.place(c), bytes(self.spc * 512))
        point = lambda n, v: n.ljust(11).encode() + b"\x10" + bytes(8) + struct.pack("<H", v >> 16) + bytes(4) + struct.pack("<HI", v & 0xFFFF, 0)
        self.ecrire(self.place(c), point(".", c) + point("..", 0))
        self.entrees.append(point(nom.split(".")[0].ljust(8) + "ROM", c))

    def fermer(self, sain=True):
        d = b"".join(self.entrees)
        if self.bits == 16:
            self.ecrire(self.racine * 512, d)
        else:
            pas = self.spc * 512
            manque = -(-(len(d) + 1) // pas) - 1
            if manque > 0:                                  # la racine s'étend, en morceaux
                suite = self.chaine(manque, True)
                self.lier(self.dir[0], suite[0])
                self.dir += suite
            d = d.ljust(len(self.dir) * pas, b"\0")
            for i, c in enumerate(self.dir):
                self.ecrire(self.place(c), d[i * pas:(i + 1) * pas])
        self.f.close()
        partition = self.chemin + ".part"
        r = subprocess.run(["fsck.vfat", "-n", partition], env=OUTILS, capture_output=True, text=True)
        # seul défaut admis : le résumé des places libres, que ce programme ne tient pas à jour
        plaintes = [l for l in r.stdout.splitlines()[1:] if l and "ree cluster summary" not in l and "ree cluster count" not in l
                    and "utomatically" not in l and "Leaving" not in l and " files, " not in l and "Auto-correct" not in l]
        if sain and plaintes:
            sys.exit("fsck.vfat, %s :\n%s" % (self.chemin, r.stdout))
        if self.debut:
            with open(partition, "rb") as s, open(self.chemin, "wb") as f:
                n = os.path.getsize(partition)
                mbr = bytearray(512)
                mbr[446:462] = bytes([0, 0, 0, 0, 0x0C, 0, 0, 0]) + struct.pack("<II", self.debut // 512, n // 512)
                mbr[510:] = b"\x55\xaa"
                f.write(mbr)
                f.seek(self.debut)
                f.write(s.read())
            os.remove(partition)
        else:
            os.rename(partition, self.chemin)
        dossier = self.chemin + ".d"
        os.makedirs(dossier, exist_ok=True)
        for liste, fin in (self.liste, ""), (self.disquettes, ".imd"):
            with open(self.chemin + fin + ".txt", "w", encoding="latin-1") as t:
                for i, (nom, donnees) in enumerate(liste[:63]):
                    t.write("%s|%s\n" % (nom, "-" if donnees is None else "%s/%d%s" % (dossier, i, fin)))
                    if donnees is not None:
                        with open("%s/%d%s" % (dossier, i, fin), "wb") as f:
                            f.write(donnees)


NOMS = ["Long nom.rom", "a.rom", "Treize ltr.rom", "Quatorze l.rom", "Un nom de 26 lettres !!.rom", "Vingt-sept lettres, un.rom!", "Trente et une lettres ici !.rom",
        "Trente-deux lettres, tout ça.rom", "Trente-trois lettres, coupé !.rom", "Un nom vraiment très long, bien plus que ce que la liste en montre.rom",
        "Été à Noël.rom", "Œuvre 日本 😀.rom", "x" * 255]


def imd(pistes, sorte=1):
    d = b"IMD 1.18: essai\r\n\x1a"
    for c in range(pistes):
        d += bytes([5, c, 0, 10, 1]) + bytes(range(1, 11))
        for _ in range(10):
            d += bytes([sorte]) + random.randbytes(256 if sorte & 1 else 1)
    return d


def remplir(v, jeu, images=()):
    v.fichier("JEU.ROM", jeu)
    v.fichier("UN.ROM", b"\x5a")
    v.fichier("LISEZMOI.TXT", b"texte", visible=False)
    v.fichier("PLEIN.BIN", random.randbytes(65536), trou=True)
    v.fichier("TROP.ROM", random.randbytes(65537), visible=False)
    v.fichier("VIDE.ROM", b"", visible=False)
    v.efface("ANCIEN.ROM")
    v.dossier("SOUS.ROM")
    v.fichier("CACHE.ROM", b"abc", attr=0x22, visible=False)
    for i, nom in enumerate(NOMS):
        v.fichier("LONG~%s.ROM" % chr(65 + i), random.randbytes(1025 + i), long_=nom, trou=i % 2 == 0)
    v.fichier("WINDOWS.ROM", b"w", minuscules=24)
    v.fichier("MELANGE.BIN", b"m", minuscules=16)
    v.fichier("PETITE.IMD", imd(3), long_="Petite disquette.imd")
    v.fichier("DEUX.IMD", imd(80, 2), trou=True)            # secteurs d'un seul octet répété : la carte SD attend
    v.fichier("FAUSSE.IMD", random.randbytes(3000))
    v.fichier("COURTE.IMD", imd(4)[:-700], trou=True)
    v.fichier("SUITE.IMD", imd(2) + random.randbytes(9000)) # refusée bien avant la fin
    v.fichier("ENORME.IMD", bytes(2 << 20 | 1), visible=False) if v.bits == 32 else None
    for i, f in enumerate(images):
        with open(f, "rb") as s:
            v.fichier("VRAIE%d.IMD" % i, s.read(), trou=True, long_=os.path.basename(f))
    v.fichier("S512.ROM", random.randbytes(512))
    v.fichier("S32K.BIN", random.randbytes(32768), trou=True)


def main():
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    random.seed(1)
    roms, images = [a for a in sys.argv[2:] if a.endswith(".rom")], [a for a in sys.argv[2:] if a.endswith(".imd")]
    jeu = open(roms[0], "rb").read() if roms else random.randbytes(20000)
    v = Fat(d + "/fat16.img", 16 << 20, 16, 4)
    remplir(v, jeu)
    v.fermer()
    v = Fat(d + "/fat32.img", 40 << 20, 32, 1, debut=2048)
    remplir(v, jeu)
    for i in range(70):                                     # plus que la liste n'en garde
        v.fichier("N%d.ROM" % i, random.randbytes(1 + 37 * i))
    v.fermer()
    v = Fat(d + "/fat32_8.img", 300 << 20, 32, 8)
    remplir(v, jeu, images)
    v.fermer()
    v = Fat(d + "/coupe.img", 16 << 20, 16, 4)
    v.fichier("ABIME.ROM", random.randbytes(30000), coupe=True)
    v.fichier("BON.ROM", random.randbytes(3000))
    for i, defaut in enumerate(("somme", "trou", "debut")):
        v.fichier("MAUVAIS%d.ROM" % i, random.randbytes(30), long_="Un nom long en trois morceaux, abîmé.rom", defaut=defaut)
    v.fichier("EFFACE.ROM", b"abc", long_="Ce fichier est effacé.rom", defaut="efface", visible=False)
    v.fichier("COURT.ROM", b"abc")                          # n'hérite pas du nom d'avant
    v.fichier("LONG~1.ROM", b"abcd", long_="Et un bon pour finir.rom")
    v.fichier("COUPEE.IMD", imd(40), coupe=True)
    v.fermer(sain=False)
    with open(d + "/exfat.img", "wb") as f:                 # en-tête d'une exFAT
        f.write((b"\xeb\x76\x90EXFAT   " + bytes(499)) + b"\x55\xaa" + bytes(1 << 20))
    open(d + "/exfat.img.txt", "w").close()


main()
